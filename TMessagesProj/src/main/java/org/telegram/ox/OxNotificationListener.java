package org.telegram.ox;

import android.service.notification.NotificationListenerService;

/**
 * 通知使用权服务。
 *
 * <p>「最近在听」要读媒体通知，必须先在 manifest 里声明一个
 * {@link NotificationListenerService}，系统设置里才会出现本应用的授权条目。
 * 原来只写了跳转代码、没声明服务，设置页没有条目，打开即关闭——用户点
 * 「去授权」什么也看不到（G02 实测）。
 *
 * <p>本类只做声明与授权入口。真正的媒体通知解析在后续版本接入；现在
 * 授权状态由 {@link OxMusicAccess} 读系统设置判断，不伪造「已授权」。
 */
public class OxNotificationListener extends NotificationListenerService {
}
