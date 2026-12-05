package main

import (
	"bytes"
	"context"
	"encoding/binary"
	"encoding/json"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"
)

type fakeTailnetController struct {
	lastPrefs      prefsPayload
	loginTriggered bool
	loggedOut      bool
	stopped        bool
}

func (f *fakeTailnetController) Status(ctx context.Context) (statusResponse, error) {
	return statusResponse{
		BackendState:        "Running",
		TailscaleIPs:        []string{"100.64.0.12"},
		MagicDNSName:        "orionekox.tailnet.ts.net",
		AdvertisingExitNode: f.lastPrefs.AdvertiseExitNode != nil && *f.lastPrefs.AdvertiseExitNode,
		Peers: []peerInfo{
			{
				ID:             "node1",
				HostName:       "home-exit",
				DNSName:        "home-exit.tailnet.ts.net",
				TailscaleIPs:   []string{"100.64.0.1"},
				Online:         true,
				ExitNodeOption: true,
			},
		},
	}, nil
}

func (f *fakeTailnetController) ApplyPrefs(ctx context.Context, p prefsPayload) error {
	f.lastPrefs = p
	return nil
}

func (f *fakeTailnetController) TriggerLogin(ctx context.Context) error {
	f.loginTriggered = true
	return nil
}

func (f *fakeTailnetController) Logout(ctx context.Context) error {
	f.loggedOut = true
	return nil
}

func (f *fakeTailnetController) Stop() {
	f.stopped = true
}

func TestControlMuxAuthAndPrefs(t *testing.T) {
	fake := &fakeTailnetController{}
	mux := newControlMux(fake, "secret-tok")

	// Unauthorized request should return 401
	req := httptest.NewRequest(http.MethodGet, "/status", nil)
	rec := httptest.NewRecorder()
	mux.ServeHTTP(rec, req)
	if rec.Code != http.StatusUnauthorized {
		t.Fatalf("expected 401, got %d", rec.Code)
	}

	// Authorized /prefs with advertiseExitNode=true
	body := `{"advertiseExitNode":true,"exitNode":"100.64.0.1","allowLanAccess":true}`
	req = httptest.NewRequest(http.MethodPost, "/prefs", strings.NewReader(body))
	req.Header.Set("Authorization", "Bearer secret-tok")
	rec = httptest.NewRecorder()
	mux.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200, got %d (%s)", rec.Code, rec.Body.String())
	}
	if fake.lastPrefs.AdvertiseExitNode == nil || !*fake.lastPrefs.AdvertiseExitNode {
		t.Fatalf("expected AdvertiseExitNode=true")
	}
	if fake.lastPrefs.ExitNode == nil || *fake.lastPrefs.ExitNode != "100.64.0.1" {
		t.Fatalf("expected ExitNode=100.64.0.1")
	}

	// Authorized /status
	req = httptest.NewRequest(http.MethodGet, "/status", nil)
	req.Header.Set("Authorization", "Bearer secret-tok")
	rec = httptest.NewRecorder()
	mux.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200, got %d", rec.Code)
	}
	var st statusResponse
	if err := json.Unmarshal(rec.Body.Bytes(), &st); err != nil {
		t.Fatalf("decode status: %v", err)
	}
	if !st.AdvertisingExitNode || len(st.Peers) != 1 || !st.Peers[0].ExitNodeOption {
		t.Fatalf("unexpected status response: %+v", st)
	}

	// Authorized /login
	req = httptest.NewRequest(http.MethodPost, "/login", nil)
	req.Header.Set("Authorization", "Bearer secret-tok")
	rec = httptest.NewRecorder()
	mux.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK || !fake.loginTriggered {
		t.Fatalf("expected /login 200 and loginTriggered=true, got %d", rec.Code)
	}
}

func TestHTTPAndSOCKS5Proxy(t *testing.T) {
	targetSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_, _ = io.WriteString(w, "ok-from-target")
	}))
	defer targetSrv.Close()

	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	dialFn := (&net.Dialer{}).DialContext

	httpLn, httpPort, err := listenLoopback("127.0.0.1:0")
	if err != nil {
		t.Fatalf("http listen: %v", err)
	}
	go func() { _ = serveHTTPProxy(ctx, httpLn, dialFn) }()

	socksLn, socksPort, err := listenLoopback("127.0.0.1:0")
	if err != nil {
		t.Fatalf("socks listen: %v", err)
	}
	go func() { _ = serveSOCKS5(ctx, socksLn, dialFn) }()

	// 1. Plain HTTP via HTTP proxy
	proxyURL, _ := url.Parse("http://127.0.0.1:" + itoa(httpPort))
	client := &http.Client{Transport: &http.Transport{Proxy: http.ProxyURL(proxyURL)}}
	resp, err := client.Get(targetSrv.URL)
	if err != nil {
		t.Fatalf("http proxy get: %v", err)
	}
	raw, _ := io.ReadAll(resp.Body)
	_ = resp.Body.Close()
	if string(raw) != "ok-from-target" {
		t.Fatalf("unexpected http proxy body: %q", string(raw))
	}

	// 2. SOCKS5 CONNECT to targetSrv
	u, _ := url.Parse(targetSrv.URL)
	host, portStr, _ := net.SplitHostPort(u.Host)
	conn, err := net.Dial("tcp", "127.0.0.1:"+itoa(socksPort))
	if err != nil {
		t.Fatalf("dial socks5: %v", err)
	}
	defer conn.Close()

	_, _ = conn.Write([]byte{0x05, 0x01, 0x00})
	greet := make([]byte, 2)
	if _, err := io.ReadFull(conn, greet); err != nil || !bytes.Equal(greet, []byte{0x05, 0x00}) {
		t.Fatalf("bad socks5 greeting: %v %v", greet, err)
	}

	var p uint16
	for _, ch := range portStr {
		p = p*10 + uint16(ch-'0')
	}
	req := bytes.NewBuffer([]byte{0x05, 0x01, 0x00, 0x03, byte(len(host))})
	req.WriteString(host)
	_ = binary.Write(req, binary.BigEndian, p)
	_, _ = conn.Write(req.Bytes())

	reply := make([]byte, 10)
	if _, err := io.ReadFull(conn, reply); err != nil || reply[1] != 0x00 {
		t.Fatalf("bad socks5 connect reply: %v %v", reply, err)
	}
	_, _ = io.WriteString(conn, "GET / HTTP/1.1\r\nHost: "+u.Host+"\r\nConnection: close\r\n\r\n")
	socksResp, _ := io.ReadAll(conn)
	if !strings.Contains(string(socksResp), "ok-from-target") {
		t.Fatalf("unexpected socks5 response: %q", string(socksResp))
	}
}

func itoa(n int) string {
	return url.PathEscape(strings.TrimSpace(
		func() string {
			b, _ := json.Marshal(n)
			return string(b)
		}(),
	))
}
