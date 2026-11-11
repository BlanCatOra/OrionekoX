# 字体归因与许可

本目录（`assets/oxfonts/`）分发 4 个 TTF 字体文件。两份字体都采用 SIL Open Font License 1.1（OFL-1.1），
全文见 `assets/oxlicenses/OFL-1.1.txt`。

OFL-1.1 §1 要求「每份副本附版权声明与许可」，本文件即该声明。

---

## Crimson Pro

| 项 | 值 |
|---|---|
| 文件 | `CrimsonPro-Regular.ttf`、`CrimsonPro-SemiBold.ttf` |
| 家族名 | Crimson Pro |
| 版本 | Version 1.003 |
| 版权 | Copyright 2018 The Crimson Pro Project Authors (https://github.com/Fonthausen/CrimsonPro) |
| 许可 | SIL Open Font License 1.1 |
| 许可全文 | https://scripts.sil.org/OFL |
| 上游仓库 | https://github.com/Fonthausen/CrimsonPro |

**用途**：OxUI 的衬线字体（Agent 名字、日记标题等）。

---

## DM Sans

| 项 | 值 |
|---|---|
| 文件 | `DMSans-Regular.ttf`、`DMSans-Medium.ttf` |
| 家族名 | DM Sans 9pt |
| 版本 | Version 4.004;gftools[0.9.30] |
| 版权 | Copyright 2014 The DM Sans Project Authors (https://github.com/googlefonts/dm-fonts) |
| 许可 | SIL Open Font License 1.1 |
| 许可全文 | https://scripts.sil.org/OFL |
| 上游仓库 | https://github.com/googlefonts/dm-fonts |

**用途**：OxUI 的无衬线字体（界面正文、按钮、标签）。

---

## OFL-1.1 摘要（非法律文本，以全文为准）

在 OFL-1.1 下你可以：

- **自由使用**：商用、嵌入、修改、再分发，无需付费
- **自由修改**：改字形、改字距、做子集
- **自由嵌入**：嵌入到应用、文档、网页里

条件：

- 再分发时必须附本版权声明与许可全文
- 修改后的字体不能再用原「保留字体名」（Reserved Font Name）
- 字体本身不能单独售卖（可以随软件一起卖）

---

## 版权信息怎么来的

不是抄的，是用 Python 直接读 TTF 的 `name` 表（nameID 0 = Copyright、1 = Family、
5 = Version、14 = LicenseURL）得到的。

```
── CrimsonPro-Regular.ttf ──
  Copyright: Copyright 2018 The Crimson Pro Project Authors (https://github.com/Fonthausen/CrimsonPro)
  Family: Crimson Pro
  Version: Version 1.003
  LicenseURL: https://scripts.sil.org/OFL
── DMSans-Regular.ttf ──
  Copyright: Copyright 2014 The DM Sans Project Authors (https://github.com/googlefonts/dm-fonts)
  Family: DM Sans 9pt
  Version: Version 4.004;gftools[0.9.30]
  LicenseURL: https://scripts.sil.org/OFL
```

---

## 待办

- [ ] 将来加入新字体时同步更新本文件与 `OFL-1.1.txt`
- [ ] `OxSettingsActivity.showOssLicenses()` 的组件清单里加一行「字体（OFL-1.1）」
