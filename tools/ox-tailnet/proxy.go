package main

import (
	"bufio"
	"context"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"strconv"
	"strings"
	"time"
)

// DialFunc abstracts outbound dialing (tsnet.Server.Dial in production,
// net.Dialer.DialContext in unit tests).
type DialFunc func(ctx context.Context, network, addr string) (net.Conn, error)

// serveHTTPProxy handles HTTP CONNECT tunneling and plain HTTP proxy requests
// over an injected userspace DialFunc.
func serveHTTPProxy(ctx context.Context, ln net.Listener, dial DialFunc) error {
	srv := &http.Server{
		Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if r.Method == http.MethodConnect {
				handleHTTPConnect(ctx, w, r, dial)
				return
			}
			handleHTTPForward(ctx, w, r, dial)
		}),
	}
	go func() {
		<-ctx.Done()
		_ = srv.Close()
	}()
	err := srv.Serve(ln)
	if errors.Is(err, http.ErrServerClosed) || errors.Is(err, net.ErrClosed) {
		return nil
	}
	return err
}

func handleHTTPConnect(ctx context.Context, w http.ResponseWriter, r *http.Request, dial DialFunc) {
	target := r.Host
	if !strings.Contains(target, ":") {
		target += ":443"
	}
	dialCtx, cancel := context.WithTimeout(ctx, 20*time.Second)
	defer cancel()

	upstream, err := dial(dialCtx, "tcp", target)
	if err != nil {
		http.Error(w, err.Error(), http.StatusBadGateway)
		return
	}

	hj, ok := w.(http.Hijacker)
	if !ok {
		_ = upstream.Close()
		http.Error(w, "hijack unsupported", http.StatusInternalServerError)
		return
	}
	clientConn, bufRW, err := hj.Hijack()
	if err != nil {
		_ = upstream.Close()
		return
	}
	_, _ = clientConn.Write([]byte("HTTP/1.1 200 Connection Established\r\n\r\n"))

	if bufRW != nil && bufRW.Reader.Buffered() > 0 {
		buffered := make([]byte, bufRW.Reader.Buffered())
		if n, _ := io.ReadFull(bufRW.Reader, buffered); n > 0 {
			_, _ = upstream.Write(buffered[:n])
		}
	}
	pipeConns(clientConn, upstream)
}

func handleHTTPForward(ctx context.Context, w http.ResponseWriter, r *http.Request, dial DialFunc) {
	outReq := r.Clone(ctx)
	outReq.RequestURI = ""
	if outReq.URL.Scheme == "" {
		outReq.URL.Scheme = "http"
	}
	if outReq.URL.Host == "" {
		outReq.URL.Host = r.Host
	}
	outReq.Header.Del("Proxy-Connection")
	outReq.Header.Del("Proxy-Authorization")

	transport := &http.Transport{
		DialContext:           dial,
		DisableKeepAlives:     true,
		ResponseHeaderTimeout: 30 * time.Second,
	}
	defer transport.CloseIdleConnections()

	resp, err := transport.RoundTrip(outReq)
	if err != nil {
		http.Error(w, err.Error(), http.StatusBadGateway)
		return
	}
	defer resp.Body.Close()

	for k, vals := range resp.Header {
		for _, v := range vals {
			w.Header().Add(k, v)
		}
	}
	w.WriteHeader(resp.StatusCode)
	_, _ = io.Copy(w, resp.Body)
}

// serveSOCKS5 runs a minimal RFC 1928 SOCKS5 server (no-auth, CONNECT command)
// on loopback, forwarding streams via dial.
func serveSOCKS5(ctx context.Context, ln net.Listener, dial DialFunc) error {
	go func() {
		<-ctx.Done()
		_ = ln.Close()
	}()
	for {
		conn, err := ln.Accept()
		if err != nil {
			if ctx.Err() != nil || errors.Is(err, net.ErrClosed) {
				return nil
			}
			continue
		}
		go handleSOCKS5Conn(ctx, conn, dial)
	}
}

func handleSOCKS5Conn(ctx context.Context, conn net.Conn, dial DialFunc) {
	defer func() {
		// pipeConns closes conn when active; close here if we return early.
	}()
	br := bufio.NewReader(conn)

	ver, err := br.ReadByte()
	if err != nil || ver != 0x05 {
		_ = conn.Close()
		return
	}
	nMethods, err := br.ReadByte()
	if err != nil {
		_ = conn.Close()
		return
	}
	methods := make([]byte, int(nMethods))
	if _, err := io.ReadFull(br, methods); err != nil {
		_ = conn.Close()
		return
	}
	hasNoAuth := false
	for _, m := range methods {
		if m == 0x00 {
			hasNoAuth = true
			break
		}
	}
	if !hasNoAuth {
		_, _ = conn.Write([]byte{0x05, 0xFF})
		_ = conn.Close()
		return
	}
	_, _ = conn.Write([]byte{0x05, 0x00})

	reqHead := make([]byte, 4)
	if _, err := io.ReadFull(br, reqHead); err != nil {
		_ = conn.Close()
		return
	}
	if reqHead[0] != 0x05 || reqHead[1] != 0x01 {
		_, _ = conn.Write([]byte{0x05, 0x07, 0x00, 0x01, 0, 0, 0, 0, 0, 0})
		_ = conn.Close()
		return
	}

	var host string
	switch reqHead[3] {
	case 0x01: // IPv4
		ip := make([]byte, 4)
		if _, err := io.ReadFull(br, ip); err != nil {
			_ = conn.Close()
			return
		}
		host = net.IP(ip).String()
	case 0x03: // Domain
		l, err := br.ReadByte()
		if err != nil {
			_ = conn.Close()
			return
		}
		domain := make([]byte, int(l))
		if _, err := io.ReadFull(br, domain); err != nil {
			_ = conn.Close()
			return
		}
		host = string(domain)
	case 0x04: // IPv6
		ip := make([]byte, 16)
		if _, err := io.ReadFull(br, ip); err != nil {
			_ = conn.Close()
			return
		}
		host = net.IP(ip).String()
	default:
		_, _ = conn.Write([]byte{0x05, 0x08, 0x00, 0x01, 0, 0, 0, 0, 0, 0})
		_ = conn.Close()
		return
	}

	portBuf := make([]byte, 2)
	if _, err := io.ReadFull(br, portBuf); err != nil {
		_ = conn.Close()
		return
	}
	port := binary.BigEndian.Uint16(portBuf)
	target := net.JoinHostPort(host, strconv.Itoa(int(port)))

	dialCtx, cancel := context.WithTimeout(ctx, 20*time.Second)
	defer cancel()
	upstream, err := dial(dialCtx, "tcp", target)
	if err != nil {
		_, _ = conn.Write([]byte{0x05, 0x05, 0x00, 0x01, 0, 0, 0, 0, 0, 0})
		_ = conn.Close()
		return
	}

	_, _ = conn.Write([]byte{0x05, 0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0})
	if br.Buffered() > 0 {
		extra := make([]byte, br.Buffered())
		if n, _ := io.ReadFull(br, extra); n > 0 {
			_, _ = upstream.Write(extra[:n])
		}
	}
	pipeConns(conn, upstream)
}

func pipeConns(a, b net.Conn) {
	go func() {
		_, _ = io.Copy(b, a)
		_ = b.Close()
		_ = a.Close()
	}()
	_, _ = io.Copy(a, b)
	_ = a.Close()
	_ = b.Close()
}

func listenLoopback(addr string) (net.Listener, int, error) {
	if strings.TrimSpace(addr) == "" {
		addr = "127.0.0.1:0"
	}
	host, _, err := net.SplitHostPort(addr)
	if err != nil {
		return nil, 0, fmt.Errorf("invalid listen addr %q: %w", addr, err)
	}
	ip := net.ParseIP(host)
	if host != "localhost" && (ip == nil || !ip.IsLoopback()) {
		return nil, 0, fmt.Errorf("refusing non-loopback listen addr %q", addr)
	}
	ln, err := net.Listen("tcp", addr)
	if err != nil {
		return nil, 0, err
	}
	tcpAddr, ok := ln.Addr().(*net.TCPAddr)
	if !ok {
		_ = ln.Close()
		return nil, 0, fmt.Errorf("unexpected listener addr %T", ln.Addr())
	}
	return ln, tcpAddr.Port, nil
}
