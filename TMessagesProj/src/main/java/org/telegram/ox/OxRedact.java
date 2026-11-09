package org.telegram.ox;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * 诊断文本脱敏。
 *
 * <p>导出诊断前必须过这一层：密钥、token、cookie、私钥、密码、邮箱、
 * 手机号、本机绝对路径都要抹掉。规则按「先具体后宽泛」排序，避免宽泛
 * 规则把具体规则已经替换掉的占位符再改一遍。
 *
 * <p>纯 Java，可跑普通 JUnit。不读任何真实凭据，只处理传入的字符串。
 */
public final class OxRedact {

    /** 一条脱敏规则。 */
    static final class Rule {
        final Pattern pattern;
        final String replacement;
        final String name;

        Rule(String name, String regex, String replacement) {
            this.name = name;
            this.pattern = Pattern.compile(regex, Pattern.CASE_INSENSITIVE);
            this.replacement = replacement;
        }
    }

    /**
     * 规则表。顺序有意义：先抹掉带前缀的密钥，再抹通用 key=value，
     * 最后处理路径和联系方式。
     */
    private static final List<Rule> RULES;

    static {
        List<Rule> rules = new ArrayList<>();

        // 私钥块：整段抹掉，不能只抹头尾。
        rules.add(new Rule("private_key",
                "-----BEGIN [A-Z ]*PRIVATE KEY-----[\\s\\S]*?-----END [A-Z ]*PRIVATE KEY-----",
                "[redacted private key]"));

        // 常见云厂商/服务密钥前缀。
        // 分两条：带分隔符的（sk-xxx、ghp_xxx）和 AWS 那种直接连写的
        // （AKIA + 16 位大写字母数字）。
        rules.add(new Rule("prefixed_key",
                "\\b(sk|pk|rk|ghp|gho|ghu|ghs|ghr|github_pat|xox[baprs])[_-][A-Za-z0-9_-]{12,}",
                "[redacted key]"));
        rules.add(new Rule("aws_key",
                "\\b(AKIA|ASIA)[A-Z0-9]{12,}", "[redacted key]"));

        // JWT。
        rules.add(new Rule("jwt",
                "\\beyJ[A-Za-z0-9_-]{10,}\\.[A-Za-z0-9_-]{10,}\\.[A-Za-z0-9_-]{10,}",
                "[redacted jwt]"));

        // Authorization 头。
        rules.add(new Rule("auth_header",
                "(Authorization\\s*[:=]\\s*)(Bearer\\s+)?[^\\s,;\\\"']+",
                "$1[redacted]"));

        // key=value / key: value 形式的敏感字段。
        rules.add(new Rule("assignment",
                "(?i)\\b(api[_-]?key|apikey|access[_-]?token|refresh[_-]?token|token|secret|"
                        + "password|passwd|pwd|cookie|session[_-]?id|client[_-]?secret|"
                        + "private[_-]?key)\\b\\s*[:=]\\s*(\"[^\"]*\"|'[^']*'|[^\\s,;&\\\"']+)",
                "$1=[redacted]"));

        // URL 里的凭据与查询参数。
        rules.add(new Rule("url_credentials",
                "://[^/@\\s]+:[^/@\\s]+@", "://[redacted]@"));
        rules.add(new Rule("url_query",
                "([?&](?:key|token|secret|password|sig|signature|access_token)=)[^&\\s#]+",
                "$1[redacted]"));

        // 邮箱。
        rules.add(new Rule("email",
                "\\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}\\b", "[redacted email]"));

        // 中国大陆手机号。
        rules.add(new Rule("phone_cn",
                "(?<!\\d)1[3-9]\\d{9}(?!\\d)", "[redacted phone]"));

        // 本机绝对路径：/home/<user>/...、/Users/<user>/...、C:\\Users\\<user>\\...
        rules.add(new Rule("home_path",
                "(/home/|/Users/)[^/\\s]+", "$1[user]"));
        rules.add(new Rule("windows_home",
                "([A-Za-z]:\\\\Users\\\\)[^\\\\\\s]+", "$1[user]"));

        RULES = Collections.unmodifiableList(rules);
    }

    private OxRedact() {
    }

    /** 脱敏一段文本。null 返回空串。 */
    @NonNull
    public static String text(@Nullable String input) {
        if (input == null || input.isEmpty()) return "";
        String out = input;
        for (Rule rule : RULES) {
            out = rule.pattern.matcher(out).replaceAll(rule.replacement);
        }
        return out;
    }

    /**
     * 脱敏并限制长度。
     *
     * <p>诊断导出不能无限长：单条太长就截断并标记，避免把整个日志库
     * 塞进一个文件。
     */
    @NonNull
    public static String text(@Nullable String input, int maxChars) {
        String out = text(input);
        if (maxChars > 0 && out.length() > maxChars) {
            return out.substring(0, maxChars) + "\n…(truncated)";
        }
        return out;
    }

    /** 命中的规则名，用于自检；不返回命中内容。 */
    @NonNull
    public static List<String> hits(@Nullable String input) {
        List<String> out = new ArrayList<>();
        if (input == null || input.isEmpty()) return out;
        for (Rule rule : RULES) {
            Matcher m = rule.pattern.matcher(input);
            if (m.find()) out.add(rule.name);
        }
        return out;
    }

    /** 规则数量，供测试固定。 */
    public static int ruleCount() {
        return RULES.size();
    }
}
