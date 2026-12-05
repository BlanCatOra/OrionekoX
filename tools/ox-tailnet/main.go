package main

import (
	"context"
	"crypto/subtle"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/netip"
	"os"
	"os/signal"
	"strings"
	"sync"
	"syscall"
	"time"

	"tailscale.com/client/local"
	"tailscale.com/ipn"
	"tailscale.com/tailcfg"
	"tailscale.com/tsnet"
)

const versionString = "ox-tailnet 1.0.0"

type prefsPayload struct {
	AdvertiseExitNode *bool   `json:"advertiseExitNode,omitempty"`
	ExitNode          *string `json:"exitNode,omitempty"`
	AllowLanAccess    *bool   `json:"allowLanAccess,omitempty"`
	AcceptDns         *bool   `json:"acceptDns,omitempty"`
}

type peerInfo struct {
	ID             string   `json:"id"`
	HostName       string   `json:"hostName"`
	DNSName        string   `json:"dnsName"`
	TailscaleIPs   []string `json:"tailscaleIps"`
	Online         bool     `json:"online"`
	ExitNodeOption bool     `json:"exitNodeOption"`
	ExitNode       bool     `json:"exitNode"`
}

type statusResponse struct {
	BackendState        string     `json:"backendState"`
	TailscaleIPs        []string   `json:"tailscaleIps"`
	MagicDNSName        string     `json:"magicDnsName"`
	AuthURL             string     `json:"authUrl"`
	AdvertisingExitNode bool       `json:"advertisingExitNode"`
	ActiveExitNode      string     `json:"activeExitNode"`
	AllowLanAccess      bool       `json:"allowLanAccess"`
	AcceptDns           bool       `json:"acceptDns"`
	Peers               []peerInfo `json:"peers"`
}

type readyAnnouncement struct {
	HTTPPort    int `json:"http_port"`
	SOCKSPort   int `json:"socks_port"`
	ControlPort int `json:"control_port"`
}

type tailnetController interface {
	Status(ctx context.Context) (statusResponse, error)
	ApplyPrefs(ctx context.Context, p prefsPayload) error
	TriggerLogin(ctx context.Context) error
	Logout(ctx context.Context) error
	Stop()
}

type tsnetController struct {
	srv *tsnet.Server
	lc  *local.Client
	mu  sync.Mutex

	advertiseExitNode bool
	exitNode          string
	allowLanAccess    bool
	acceptDns         bool
	authURL           string
	lastLoginTrigger  time.Time
	cancelFn          context.CancelFunc
}

func (c *tsnetController) watchIPNBus(ctx context.Context) {
	for {
		if ctx.Err() != nil {
			return
		}
		watcher, err := c.lc.WatchIPNBus(ctx, 0)
		if err != nil {
			select {
			case <-ctx.Done():
				return
			case <-time.After(time.Second):
				continue
			}
		}
		for {
			n, err := watcher.Next()
			if err != nil {
				_ = watcher.Close()
				break
			}
			c.mu.Lock()
			if n.BrowseToURL != nil && *n.BrowseToURL != "" {
				c.authURL = *n.BrowseToURL
			}
			if n.State != nil && *n.State == ipn.Running {
				c.authURL = ""
			}
			c.mu.Unlock()
		}
	}
}

func (c *tsnetController) TriggerLogin(ctx context.Context) error {
	c.mu.Lock()
	c.lastLoginTrigger = time.Now()
	c.mu.Unlock()
	return c.lc.StartLoginInteractive(ctx)
}

func (c *tsnetController) Status(ctx context.Context) (statusResponse, error) {
	c.mu.Lock()
	advExit := c.advertiseExitNode
	activeExit := c.exitNode
	allowLan := c.allowLanAccess
	acceptDNS := c.acceptDns
	cachedAuthURL := c.authURL
	lastTrigger := c.lastLoginTrigger
	c.mu.Unlock()

	st, err := c.lc.Status(ctx)
	if err != nil {
		return statusResponse{}, err
	}

	authURL := st.AuthURL
	if authURL != "" {
		c.mu.Lock()
		c.authURL = authURL
		c.mu.Unlock()
	} else if cachedAuthURL != "" {
		authURL = cachedAuthURL
	}

	if st.BackendState == "NeedsLogin" && authURL == "" && time.Since(lastTrigger) > 5*time.Second {
		go func() {
			loginCtx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
			defer cancel()
			_ = c.TriggerLogin(loginCtx)
		}()
	}

	var ips []string
	for _, ip := range st.TailscaleIPs {
		ips = append(ips, ip.String())
	}
	magicDNS := ""
	if st.Self != nil {
		magicDNS = strings.TrimSuffix(st.Self.DNSName, ".")
	}

	peers := make([]peerInfo, 0, len(st.Peer))
	for _, p := range st.Peer {
		var pIPs []string
		for _, ip := range p.TailscaleIPs {
			pIPs = append(pIPs, ip.String())
		}
		if p.ExitNode && activeExit == "" && len(pIPs) > 0 {
			activeExit = pIPs[0]
		}
		peers = append(peers, peerInfo{
			ID:             string(p.ID),
			HostName:       p.HostName,
			DNSName:        strings.TrimSuffix(p.DNSName, "."),
			TailscaleIPs:   pIPs,
			Online:         p.Online,
			ExitNodeOption: p.ExitNodeOption,
			ExitNode:       p.ExitNode,
		})
	}

	return statusResponse{
		BackendState:        st.BackendState,
		TailscaleIPs:        ips,
		MagicDNSName:        magicDNS,
		AuthURL:             authURL,
		AdvertisingExitNode: advExit,
		ActiveExitNode:      activeExit,
		AllowLanAccess:      allowLan,
		AcceptDns:           acceptDNS,
		Peers:               peers,
	}, nil
}

func (c *tsnetController) ApplyPrefs(ctx context.Context, p prefsPayload) error {
	c.mu.Lock()
	if p.AdvertiseExitNode != nil {
		c.advertiseExitNode = *p.AdvertiseExitNode
	}
	if p.ExitNode != nil {
		c.exitNode = strings.TrimSpace(*p.ExitNode)
	}
	if p.AllowLanAccess != nil {
		c.allowLanAccess = *p.AllowLanAccess
	}
	if p.AcceptDns != nil {
		c.acceptDns = *p.AcceptDns
	}
	advExit := c.advertiseExitNode
	exitNode := c.exitNode
	allowLan := c.allowLanAccess
	acceptDNS := c.acceptDns
	c.mu.Unlock()

	var routes []netip.Prefix
	if advExit {
		routes = []netip.Prefix{
			netip.MustParsePrefix("0.0.0.0/0"),
			netip.MustParsePrefix("::/0"),
		}
	}

	mp := &ipn.MaskedPrefs{
		Prefs: ipn.Prefs{
			AdvertiseRoutes:        routes,
			ExitNodeAllowLANAccess: allowLan,
			CorpDNS:                acceptDNS,
		},
		AdvertiseRoutesSet:        true,
		ExitNodeAllowLANAccessSet: true,
		CorpDNSSet:                true,
	}

	if exitNode == "" {
		mp.Prefs.ExitNodeID = ""
		mp.Prefs.ExitNodeIP = netip.Addr{}
		mp.ExitNodeIDSet = true
		mp.ExitNodeIPSet = true
	} else if addr, err := netip.ParseAddr(exitNode); err == nil {
		mp.Prefs.ExitNodeIP = addr
		mp.Prefs.ExitNodeID = ""
		mp.ExitNodeIPSet = true
		mp.ExitNodeIDSet = true
	} else {
		st, err := c.lc.Status(ctx)
		var matchedID tailcfg.StableNodeID
		if err == nil {
			needle := strings.TrimSuffix(strings.ToLower(exitNode), ".")
			for _, peer := range st.Peer {
				dns := strings.TrimSuffix(strings.ToLower(peer.DNSName), ".")
				host := strings.ToLower(peer.HostName)
				if string(peer.ID) == exitNode || host == needle || dns == needle {
					matchedID = peer.ID
					break
				}
			}
		}
		if matchedID != "" {
			mp.Prefs.ExitNodeID = matchedID
		} else {
			mp.Prefs.ExitNodeID = tailcfg.StableNodeID(exitNode)
		}
		mp.ExitNodeIDSet = true
	}

	_, err := c.lc.EditPrefs(ctx, mp)
	return err
}

func (c *tsnetController) Logout(ctx context.Context) error {
	return c.lc.Logout(ctx)
}

func (c *tsnetController) Stop() {
	if c.cancelFn != nil {
		c.cancelFn()
	}
}

func newControlMux(ctrl tailnetController, token string) http.Handler {
	mux := http.NewServeMux()
	authWrap := func(next http.HandlerFunc) http.HandlerFunc {
		return func(w http.ResponseWriter, r *http.Request) {
			if token != "" {
				expected := "Bearer " + token
				got := r.Header.Get("Authorization")
				if subtle.ConstantTimeCompare([]byte(got), []byte(expected)) != 1 {
					http.Error(w, "unauthorized", http.StatusUnauthorized)
					return
				}
			}
			next(w, r)
		}
	}

	mux.HandleFunc("/status", authWrap(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet {
			http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
			return
		}
		st, err := ctrl.Status(r.Context())
		if err != nil {
			http.Error(w, err.Error(), http.StatusInternalServerError)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(st)
	}))

	mux.HandleFunc("/prefs", authWrap(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
			return
		}
		var payload prefsPayload
		if err := json.NewDecoder(r.Body).Decode(&payload); err != nil {
			http.Error(w, err.Error(), http.StatusBadRequest)
			return
		}
		if err := ctrl.ApplyPrefs(r.Context(), payload); err != nil {
			http.Error(w, err.Error(), http.StatusInternalServerError)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(map[string]any{"ok": true})
	}))

	mux.HandleFunc("/login", authWrap(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
			return
		}
		if err := ctrl.TriggerLogin(r.Context()); err != nil {
			http.Error(w, err.Error(), http.StatusInternalServerError)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(map[string]any{"ok": true})
	}))

	mux.HandleFunc("/logout", authWrap(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
			return
		}
		if err := ctrl.Logout(r.Context()); err != nil {
			http.Error(w, err.Error(), http.StatusInternalServerError)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(map[string]any{"ok": true})
	}))

	mux.HandleFunc("/stop", authWrap(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(map[string]any{"ok": true})
		go ctrl.Stop()
	}))

	return mux
}

func main() {
	var (
		showVersion       bool
		stateDir          string
		hostname          string
		loginServer       string
		authKeyEnv        string
		advertiseExitNode bool
		exitNode          string
		allowLanAccess    bool
		acceptDns         bool
		httpListen        string
		socksListen       string
		controlListen     string
		controlTokenEnv   string
	)

	flag.BoolVar(&showVersion, "version", false, "print version and exit")
	flag.StringVar(&stateDir, "state-dir", "", "tsnet state directory")
	flag.StringVar(&hostname, "hostname", "orionekox", "tailnet node hostname")
	flag.StringVar(&loginServer, "login-server", "https://controlplane.tailscale.com", "control server URL")
	flag.StringVar(&authKeyEnv, "auth-key-env", "OX_TAILNET_AUTH_KEY", "env var containing optional auth key")
	flag.BoolVar(&advertiseExitNode, "advertise-exit-node", false, "advertise this node as an exit node (Enable Exit Node)")
	flag.StringVar(&exitNode, "exit-node", "", "remote exit node IP, hostname, or ID")
	flag.BoolVar(&allowLanAccess, "allow-lan-access", false, "allow LAN access when using an exit node")
	flag.BoolVar(&acceptDns, "accept-dns", true, "accept MagicDNS")
	flag.StringVar(&httpListen, "http-listen", "127.0.0.1:0", "loopback HTTP proxy listen address")
	flag.StringVar(&socksListen, "socks-listen", "127.0.0.1:0", "loopback SOCKS5 proxy listen address")
	flag.StringVar(&controlListen, "control-listen", "127.0.0.1:0", "loopback HTTP control listen address")
	flag.StringVar(&controlTokenEnv, "control-token-env", "OX_TAILNET_CONTROL_TOKEN", "env var containing control Bearer token")
	flag.Parse()

	if showVersion {
		fmt.Println(versionString)
		return
	}

	if strings.TrimSpace(stateDir) == "" {
		fmt.Fprintln(os.Stderr, "--state-dir is required")
		os.Exit(2)
	}
	if err := os.MkdirAll(stateDir, 0o700); err != nil {
		fmt.Fprintf(os.Stderr, "mkdir state-dir: %v\n", err)
		os.Exit(1)
	}

	authKey := strings.TrimSpace(os.Getenv(authKeyEnv))
	controlToken := strings.TrimSpace(os.Getenv(controlTokenEnv))

	ctx, cancel := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer cancel()

	// Pure userspace tsnet.Server: never allocates a kernel TUN or Android VpnService.
	srv := &tsnet.Server{
		Dir:        stateDir,
		Hostname:   hostname,
		ControlURL: loginServer,
		AuthKey:    authKey,
		Logf:       func(string, ...any) {},
		UserLogf: func(format string, args ...any) {
			msg := strings.TrimSpace(fmt.Sprintf(format, args...))
			if msg != "" {
				fmt.Fprintf(os.Stderr, "[tsnet] %s\n", msg)
			}
		},
	}
	if err := srv.Start(); err != nil {
		fmt.Fprintf(os.Stderr, "tsnet start: %v\n", err)
		os.Exit(1)
	}
	defer srv.Close()

	lc, err := srv.LocalClient()
	if err != nil {
		fmt.Fprintf(os.Stderr, "tsnet local client: %v\n", err)
		os.Exit(1)
	}

	ctrl := &tsnetController{
		srv:               srv,
		lc:                lc,
		advertiseExitNode: advertiseExitNode,
		exitNode:          strings.TrimSpace(exitNode),
		allowLanAccess:    allowLanAccess,
		acceptDns:         acceptDns,
		cancelFn:          cancel,
	}
	go ctrl.watchIPNBus(ctx)

	initCtx, initCancel := context.WithTimeout(ctx, 10*time.Second)
	if err := ctrl.ApplyPrefs(initCtx, prefsPayload{
		AdvertiseExitNode: &advertiseExitNode,
		ExitNode:          &ctrl.exitNode,
		AllowLanAccess:    &allowLanAccess,
		AcceptDns:         &acceptDns,
	}); err != nil {
		fmt.Fprintf(os.Stderr, "apply initial prefs warning: %v\n", err)
	}
	if authKey == "" {
		_ = ctrl.TriggerLogin(initCtx)
	}
	initCancel()

	httpLn, httpPort, err := listenLoopback(httpListen)
	if err != nil {
		fmt.Fprintf(os.Stderr, "http listen: %v\n", err)
		os.Exit(1)
	}
	socksLn, socksPort, err := listenLoopback(socksListen)
	if err != nil {
		fmt.Fprintf(os.Stderr, "socks listen: %v\n", err)
		os.Exit(1)
	}
	ctrlLn, ctrlPort, err := listenLoopback(controlListen)
	if err != nil {
		fmt.Fprintf(os.Stderr, "control listen: %v\n", err)
		os.Exit(1)
	}

	ctrlSrv := &http.Server{
		Handler: newControlMux(ctrl, controlToken),
	}
	go func() {
		<-ctx.Done()
		_ = ctrlSrv.Close()
	}()
	go func() {
		if err := ctrlSrv.Serve(ctrlLn); err != nil && !errors.Is(err, http.ErrServerClosed) && !errors.Is(err, net.ErrClosed) {
			fmt.Fprintf(os.Stderr, "control server: %v\n", err)
		}
	}()
	go func() {
		if err := serveHTTPProxy(ctx, httpLn, srv.Dial); err != nil {
			fmt.Fprintf(os.Stderr, "http proxy: %v\n", err)
		}
	}()
	go func() {
		if err := serveSOCKS5(ctx, socksLn, srv.Dial); err != nil {
			fmt.Fprintf(os.Stderr, "socks5 proxy: %v\n", err)
		}
	}()

	readyBytes, _ := json.Marshal(readyAnnouncement{
		HTTPPort:    httpPort,
		SOCKSPort:   socksPort,
		ControlPort: ctrlPort,
	})
	_, _ = io.WriteString(os.Stdout, string(readyBytes)+"\n")
	_ = os.Stdout.Sync()

	<-ctx.Done()
}
