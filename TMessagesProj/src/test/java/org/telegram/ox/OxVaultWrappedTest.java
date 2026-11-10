package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * L-02：MCP 请求头的加密标记判定。
 *
 * <p>{@code OxVault.wrap/unwrap} 依赖 Android Keystore，JVM 单测跑不了。
 * 但 {@code isWrapped} 是纯字符串判断，而且它是「要不要解密」的唯一开关——
 * 判错了会导致：明文被当密文去解（得到空串，配置丢失），或者密文被当明文
 * 直接发出去（token 泄露）。所以单独钉死。
 */
public class OxVaultWrappedTest {

    /** 加密后的值一定带 ox1: 前缀。 */
    @Test
    public void wrappedValueHasPrefix() {
        assertTrue(OxVault.isWrapped("ox1:AAAA"));
    }

    /** 明文 JSON 不能被判成密文。 */
    @Test
    public void plainJsonIsNotWrapped() {
        assertFalse(OxVault.isWrapped("{\"Authorization\":\"Bearer sk-xxx\"}"));
    }

    /** 空串不是密文。 */
    @Test
    public void emptyIsNotWrapped() {
        assertFalse(OxVault.isWrapped(""));
    }

    /** null 不崩，判成非密文。 */
    @Test
    public void nullIsNotWrapped() {
        assertFalse(OxVault.isWrapped(null));
    }

    /** 前缀必须完整匹配，ox1 少个冒号不算。 */
    @Test
    public void partialPrefixIsNotWrapped() {
        assertFalse(OxVault.isWrapped("ox1"));
        assertFalse(OxVault.isWrapped("ox1AAAA"));
        assertFalse(OxVault.isWrapped("OX1:AAAA"));
    }

    /** 前缀后面为空也算密文——解密会失败返回空串，但判定本身要一致。 */
    @Test
    public void prefixOnlyIsWrapped() {
        assertTrue(OxVault.isWrapped("ox1:"));
    }

    /**
     * unwrap 对非密文原样返回。
     *
     * <p>这是旧版本兼容路径：老配置里 headers 是明文 JSON，没有 ox1: 前缀。
     * 如果 unwrap 把它当密文解，会得到空串，用户的 MCP 服务器就丢了认证头。
     */
    @Test
    public void unwrapPassesThroughPlaintext() {
        String plain = "{\"X-Api-Key\":\"abc\"}";
        assertEquals(plain, OxVault.unwrap(plain));
    }

    /** unwrap(null) 原样返回 null，不崩。 */
    @Test
    public void unwrapPassesThroughNull() {
        assertEquals(null, OxVault.unwrap(null));
    }
}
