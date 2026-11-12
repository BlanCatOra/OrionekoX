package org.telegram.ox;

import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import android.util.TypedValue;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.component.OxDialog;
import org.telegram.ox.ui.font.OxFonts;

import java.lang.ref.WeakReference;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;

/**
 * M6.3 / Q9=A / 04-开发要求 §8：对外邮件发送强审批门。
 *
 * <ul>
 *   <li>校验收件人合法性并阻止 CR/LF 邮件头注入。</li>
 *   <li>对（收件人 + 主题 + 正文 + 附件列表）计算精确 SHA-256 摘要，单次有效（防重试重复外发）；
 *       审批后任意一字改动即导致摘要失配并强制重审。</li>
 *   <li>必须在可见前台 Activity 通过 {@link OxDialog} 向用户完整展示四要素并获明确点击确认后，
 *       才调起系统邮件客户端（{@code ACTION_SENDTO mailto:}）；无人值守/超时/取消一律拒绝。</li>
 * </ul>
 */
public final class OxEmailApprovalGate {

    private static final long APPROVAL_TTL_MS = 5 * 60_000L;
    private static final Map<String, Long> APPROVED_DIGESTS = new ConcurrentHashMap<>();
    @Nullable private static volatile WeakReference<Activity> foregroundActivityRef;

    private OxEmailApprovalGate() {}

    public static void trackForegroundActivity(@Nullable Activity activity) {
        foregroundActivityRef = activity == null ? null : new WeakReference<>(activity);
    }

    @Nullable
    public static Activity currentForegroundActivity() {
        WeakReference<Activity> ref = foregroundActivityRef;
        Activity a = ref == null ? null : ref.get();
        if (a != null && !a.isFinishing() && !a.isDestroyed()) return a;
        return null;
    }

    /** 校验收件人、主题、正文是否满足最低安全格式（防空收件人与邮件头注入）。 */
    @Nullable
    public static String validateDraft(@Nullable String to,
                                       @Nullable String subject,
                                       @Nullable String body) {
        if (to == null || to.trim().isEmpty()) return "missing recipient (to)";
        String cleanTo = to.trim();
        if (cleanTo.contains("\r") || cleanTo.contains("\n") || cleanTo.contains("\0")) {
            return "header injection blocked in recipient";
        }
        int at = cleanTo.indexOf('@');
        if (at <= 0 || at >= cleanTo.length() - 3 || !cleanTo.substring(at + 1).contains(".")) {
            return "invalid email address: " + cleanTo;
        }
        if (subject != null && (subject.contains("\r") || subject.contains("\n") || subject.contains("\0"))) {
            return "header injection blocked in subject";
        }
        if (body == null || body.trim().isEmpty()) {
            return "email body is empty";
        }
        return null;
    }

    /** 计算外发四要素的规范化 SHA-256 指纹。 */
    @NonNull
    public static String computeDigest(@NonNull String to,
                                       @Nullable String subject,
                                       @NonNull String body,
                                       @Nullable List<String> attachments) {
        List<String> sortedAtt = new ArrayList<>();
        if (attachments != null) {
            for (String a : attachments) {
                if (a != null && !a.trim().isEmpty()) sortedAtt.add(a.trim());
            }
            Collections.sort(sortedAtt);
        }
        String canonical = to.trim() + "\u0000"
                + (subject == null ? "" : subject.trim()) + "\u0000"
                + body.trim() + "\u0000"
                + String.join("\u0001", sortedAtt);
        try {
            MessageDigest md = MessageDigest.getInstance("SHA-256");
            byte[] hash = md.digest(canonical.getBytes(StandardCharsets.UTF_8));
            StringBuilder sb = new StringBuilder(hash.length * 2);
            for (byte b : hash) sb.append(String.format(Locale.US, "%02x", b & 0xff));
            return sb.toString();
        } catch (Throwable t) {
            return Integer.toHexString(canonical.hashCode());
        }
    }

    /** 登记一次对指定摘要的审批授权（单次有效，带有效期）。 */
    public static void recordApproval(@NonNull String digest) {
        APPROVED_DIGESTS.put(digest, System.currentTimeMillis() + APPROVAL_TTL_MS);
    }

    /**
     * 消费一次审批授权：仅当当前内容与已批准摘要逐字节一致且未过期、未被消费过时返回 true；
     * 一旦消费立即作废，防止重试导致重复外发；若审批后内容发生任何改动则失配返回 false。
     */
    public static boolean consumeApproval(@NonNull String to,
                                          @Nullable String subject,
                                          @NonNull String body,
                                          @Nullable List<String> attachments) {
        String digest = computeDigest(to, subject, body, attachments);
        Long exp = APPROVED_DIGESTS.remove(digest);
        if (exp == null) return false;
        return System.currentTimeMillis() <= exp;
    }

    public static void clearApprovalsForTest() {
        APPROVED_DIGESTS.clear();
    }

    /** 在前台 Activity 弹出完整预览确认框，用户确认后单次核销摘要并调起系统邮件客户端。 */
    @NonNull
    public static OxToolResult confirmAndSendViaSystemMail(@Nullable String to,
                                                           @Nullable String subject,
                                                           @Nullable String body,
                                                           @Nullable List<String> attachments) {
        String err = validateDraft(to, subject, body);
        if (err != null) {
            return OxToolResult.failed("error: " + err, "email_validation");
        }
        final String cleanTo = to.trim();
        final String cleanSub = subject == null ? "" : subject.trim();
        final String cleanBody = body.trim();
        final List<String> attList = attachments == null ? Collections.emptyList() : new ArrayList<>(attachments);

        Activity act = currentForegroundActivity();
        if (act == null) {
            return OxToolResult.denied(
                    "denied: 对外邮件必须在可见前台界面经用户人工审批收件人/主题/正文后才能调起，后台不可执行",
                    "email_foreground_required");
        }

        final String expectedDigest = computeDigest(cleanTo, cleanSub, cleanBody, attList);
        final CountDownLatch latch = new CountDownLatch(1);
        final AtomicBoolean approved = new AtomicBoolean(false);

        OxRuntime.runOnUi(() -> {
            if (act.isFinishing() || act.isDestroyed()) {
                latch.countDown();
                return;
            }
            int fg = OxDialog.cardForeground(act);
            int muted = OxDialog.cardSecondary(act);
            int pad = Math.round(8 * act.getResources().getDisplayMetrics().density);

            ScrollView sc = new ScrollView(act);
            LinearLayout col = new LinearLayout(act);
            col.setOrientation(LinearLayout.VERTICAL);

            TextView meta = new TextView(act);
            String attDesc = attList.isEmpty() ? "无附件" : String.join(", ", attList);
            meta.setText("收件人：" + cleanTo
                    + "\n主题：" + (cleanSub.isEmpty() ? "（无主题）" : cleanSub)
                    + "\n附件：" + attDesc);
            meta.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13.5f);
            meta.setTypeface(OxFonts.medium(act));
            meta.setTextColor(fg);
            meta.setPadding(0, 0, 0, pad);
            col.addView(meta);

            TextView bodyTv = new TextView(act);
            bodyTv.setText("── 正文预览 ──\n" + cleanBody);
            bodyTv.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f);
            bodyTv.setTextColor(muted);
            col.addView(bodyTv);
            sc.addView(col);

            android.app.Dialog d = OxDialog.formDialogValidated(
                    act,
                    "确认对外发送邮件？",
                    sc,
                    "确认调起邮件应用",
                    () -> {
                        recordApproval(expectedDigest);
                        approved.set(true);
                        latch.countDown();
                        return true;
                    },
                    latch::countDown);
            d.setOnCancelListener(dlg -> latch.countDown());
        });

        try {
            if (!latch.await(90, TimeUnit.SECONDS)) {
                return OxToolResult.denied("denied: 邮件外发审批超时，已取消外发", "email_approval_timeout");
            }
        } catch (InterruptedException ie) {
            Thread.currentThread().interrupt();
            return OxToolResult.denied("cancelled: 邮件审批被中断", "email_approval_cancelled");
        }

        if (!approved.get() || !consumeApproval(cleanTo, cleanSub, cleanBody, attList)) {
            return OxToolResult.denied("denied: 用户拒绝或邮件内容摘要校验未通过，未发送", "email_approval_rejected");
        }

        final AtomicBoolean launched = new AtomicBoolean(false);
        final CountDownLatch launchLatch = new CountDownLatch(1);
        OxRuntime.runOnUi(() -> {
            try {
                Uri uri = Uri.parse("mailto:" + Uri.encode(cleanTo));
                Intent intent = new Intent(Intent.ACTION_SENDTO, uri);
                intent.putExtra(Intent.EXTRA_EMAIL, new String[]{cleanTo});
                if (!cleanSub.isEmpty()) intent.putExtra(Intent.EXTRA_SUBJECT, cleanSub);
                intent.putExtra(Intent.EXTRA_TEXT, cleanBody);
                act.startActivity(Intent.createChooser(intent, "选择邮件客户端发送"));
                launched.set(true);
            } catch (Throwable ignored) {
                launched.set(false);
            } finally {
                launchLatch.countDown();
            }
        });
        try {
            launchLatch.await(5, TimeUnit.SECONDS);
        } catch (InterruptedException ie) {
            Thread.currentThread().interrupt();
        }
        if (!launched.get()) {
            return OxToolResult.failed("error: 未找到可用的系统邮件客户端，邮件未发出", "email_client_missing");
        }
        return OxToolResult.succeeded("approved_and_opened_mail_client: to=" + cleanTo);
    }
}
