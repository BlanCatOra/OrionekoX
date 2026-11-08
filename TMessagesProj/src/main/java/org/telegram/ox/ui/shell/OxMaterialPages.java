package org.telegram.ox.ui.shell;

/** Every OxUI destination shares the same wallpaper and independently saved visibility. */
public final class OxMaterialPages {
    public static final String[] KEYS = {"home", "chat", "settings", "terminal", "agents", "files",
            "memory", "together", "now", "weather", "music", "photo", "todo", "notes", "diary", "anniversary",
            "week", "letter", "editor", "preview", "onboarding", "other"};
    public static final String[] LABELS = {"首页", "聊天", "设置", "终端", "Agent 与资料", "设定文件",
            "记忆", "在一起", "现在", "天气", "音乐", "照片", "待办", "便签", "日记", "纪念日", "这周",
            "信件", "皮肤编辑与微调", "预览与画廊", "引导与开屏", "其他页面"};
    private OxMaterialPages() { }
    static String of(android.app.Activity activity) {
        if(activity instanceof org.telegram.ox.ui.files.OxFilesActivity || activity instanceof org.telegram.ox.ui.files.OxWaifuActivity)return "files";
        String name = activity.getClass().getSimpleName();
        switch (name) {
            case "OxHomeActivity": return "home";
            case "OxChatActivity": return "chat";
            case "OxTerminalActivity": return "terminal";
            case "OxSettingsActivity": case "OxSettingsSubActivity": case "OxWallpaperActivity":
            case "OxMcpPage": case "OxWorkflowPage": case "OxSkillsPage": case "OxToolsPage":
            case "OxWorkspacePage": case "OxBackupPage": return "settings";
            case "OxAgentsActivity": case "OxGroupPage": return "agents";
            case "OxFilesActivity": case "OxWaifuActivity": return "files";
            case "OxMemoryActivity": return "memory";
            case "OxTogetherActivity": return "now".equals(activity.getIntent().getStringExtra("kind")) ? "now" : "together";
            case "OxWeatherActivity": return "weather";
            case "OxMusicActivity": return "music";
            case "OxPhotoActivity": return "photo";
            case "OxListCardActivity":
                String key = activity.getIntent().getStringExtra("kind");
                if (key == null) key = activity.getIntent().getStringExtra("type");
                for (String candidate : new String[]{"todo", "notes", "diary", "anniversary", "week", "letter"})
                    if (candidate.equals(key)) return candidate;
                return "todo";
            case "OxTuneActivity": case "OxSkinEditorActivity": return "editor";
            case "OxFlowPreviewActivity": case "OxGalleryActivity": case "OxIconGalleryActivity": return "preview";
            case "OxSplashActivity": case "OxOnboardingOxActivity": return "onboarding";
            default: return "other";
        }
    }
}
