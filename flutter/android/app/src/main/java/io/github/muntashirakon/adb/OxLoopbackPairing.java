package io.github.muntashirakon.adb;

import org.conscrypt.Conscrypt;

import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.security.KeyStore;
import java.security.PrivateKey;
import java.security.Principal;
import java.security.SecureRandom;
import java.security.cert.CertificateException;
import java.security.cert.X509Certificate;
import java.security.interfaces.RSAPublicKey;
import java.util.Arrays;

import javax.net.ssl.KeyManager;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLSocket;
import javax.net.ssl.TrustManager;
import javax.net.ssl.X509ExtendedKeyManager;
import javax.net.ssl.X509TrustManager;

/** Native ADB pairing frames over a bounded loopback connection. */
public final class OxLoopbackPairing {
    private static final String LOOPBACK = "127.0.0.1";
    private static final int PEER_BYTES = 8192;
    private static final int GCM_TAG_BYTES = 16;

    private OxLoopbackPairing() {}

    public static void pair(Socket socket, int port, byte[] code, KeyStore.PrivateKeyEntry identity)
            throws Exception {
        X509Certificate certificate = (X509Certificate) identity.getCertificate();
        SSLContext tls = SSLContext.getInstance("TLSv1.3", Conscrypt.newProvider());
        tls.init(new KeyManager[] {identity(identity.getPrivateKey(), certificate)},
                new TrustManager[] {pairingTrust()}, new SecureRandom());
        socket.connect(new InetSocketAddress(LOOPBACK, port), 3000);
        socket.setSoTimeout(8000);
        try (SSLSocket peer = (SSLSocket) tls.getSocketFactory().createSocket(socket, LOOPBACK, port, true)) {
            peer.setEnabledProtocols(new String[] {"TLSv1.3"});
            peer.startHandshake();
            byte[] exporter = Conscrypt.exportKeyingMaterial(peer, "adb-label\0", null, 64);
            if (exporter == null || exporter.length != 64) throw new IOException("Missing TLS exporter");
            byte[] password = Arrays.copyOf(code, code.length + exporter.length);
            System.arraycopy(exporter, 0, password, code.length, exporter.length);
            PairingAuthCtx auth;
            try {
                auth = PairingAuthCtx.createAlice(password);
            } finally {
                Arrays.fill(password, (byte) 0);
                Arrays.fill(exporter, (byte) 0);
                Arrays.fill(code, (byte) 0);
            }
            if (auth == null) throw new IOException("Could not initialize pairing");
            try {
                DataInputStream in = new DataInputStream(peer.getInputStream());
                DataOutputStream out = new DataOutputStream(peer.getOutputStream());
                byte[] exchange = auth.getMsg();
                write(out, 0, exchange);
                if (!auth.initCipher(read(in, 0, exchange.length))) throw new IOException("Pairing key exchange failed");

                byte[] publicKey = AndroidPubkey.encodeWithName((RSAPublicKey) certificate.getPublicKey(), "OrionekoX");
                byte[] info = new byte[PEER_BYTES];
                System.arraycopy(publicKey, 0, info, 1, publicKey.length);
                byte[] sealed = auth.encrypt(info);
                if (sealed == null) throw new IOException("Could not encode the pairing identity");
                write(out, 1, sealed);
                byte[] receipt = auth.decrypt(read(in, 1, PEER_BYTES + GCM_TAG_BYTES));
                if (receipt == null || receipt.length != PEER_BYTES || receipt[0] != 1) {
                    throw new IOException("Pairing receipt was rejected");
                }
                Arrays.fill(receipt, (byte) 0);
            } finally {
                auth.destroy();
            }
        } finally {
            Arrays.fill(code, (byte) 0);
        }
    }

    private static byte[] read(DataInputStream in, int kind, int expectedBytes) throws IOException {
        if (in.readUnsignedByte() != 1 || in.readUnsignedByte() != kind || in.readInt() != expectedBytes) {
            throw new IOException("Invalid pairing frame");
        }
        byte[] frame = new byte[expectedBytes];
        in.readFully(frame);
        return frame;
    }

    private static void write(DataOutputStream out, int kind, byte[] data) throws IOException {
        out.writeByte(1);
        out.writeByte(kind);
        out.writeInt(data.length);
        out.write(data);
        out.flush();
    }

    private static X509ExtendedKeyManager identity(PrivateKey privateKey, X509Certificate certificate) {
        return new X509ExtendedKeyManager() {
            @Override public String[] getClientAliases(String type, Principal[] issuers) {
                return "RSA".equals(type) ? new String[] {"ox"} : null;
            }
            @Override public String chooseClientAlias(String[] types, Principal[] issuers, Socket socket) {
                for (String type : types) if ("RSA".equals(type)) return "ox";
                return null;
            }
            @Override public String[] getServerAliases(String type, Principal[] issuers) { return null; }
            @Override public String chooseServerAlias(String type, Principal[] issuers, Socket socket) { return null; }
            @Override public X509Certificate[] getCertificateChain(String alias) {
                return "ox".equals(alias) ? new X509Certificate[] {certificate} : null;
            }
            @Override public PrivateKey getPrivateKey(String alias) { return "ox".equals(alias) ? privateKey : null; }
        };
    }

    private static X509TrustManager pairingTrust() {
        // The pairing-code exchange authenticates the self-signed loopback peer and binds it to this TLS session.
        return new X509TrustManager() {
            @Override public void checkClientTrusted(X509Certificate[] chain, String authType) throws CertificateException {
                throw new CertificateException("Server role is unavailable");
            }
            @Override public void checkServerTrusted(X509Certificate[] chain, String authType) throws CertificateException {
                if (chain == null || chain.length == 0) throw new CertificateException("Missing peer identity");
            }
            @Override public X509Certificate[] getAcceptedIssuers() { return new X509Certificate[0]; }
        };
    }
}
