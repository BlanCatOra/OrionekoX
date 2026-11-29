# 心理测评

在「设置 → 个人资料 → 心理测评」打开大五人格自测。每题从 1–5 分中选择一项并保存。退出后可以继续作答，也可以在「修改答案」中按题号或题目文字查找已答题目。

完成 120 题后，打开「查看结果」查看五个维度的原始分和 30 个侧面的原始分。维度分范围为 24–120，侧面分范围为 4–20。结果用于了解本次作答反映的人格倾向。

## 在聊天中作答

在支持工具调用的 API 对话中，可以让 Agent 带你做大五人格自测。`assessment_catalog` 提供量表版本和原题目录。`ask_user_question` 传入 `assessment_id: ipip-neo-120` 后，应用在输入区逐题显示原题及选项，提交一题即保存一题。可中途取消，之后从设置或对话继续。

想改旧答案时，可以请 Agent 重新问某一题。工具同时接收原题的 `item_id`。卡片会标出当前答案，选好并提交后才保存。固定问卷向模型返回量表版本、题号和作答进度。

## 量表来源与计分

题库版本 `johnson-2014-xu-zh-cn-1` 采用 John A. Johnson（2014）编制的 IPIP-NEO-120 和 Zhongyang Xu 提供的普通话译文。题文与题号沿用普通话发布页的顺序。选项的 2 分文案使用「比较不准确」，对应 IPIP 的 *Moderately Inaccurate*。 [普通话题项](https://ipip.ori.org/Mandarin%20translation%20of%20IPIP-NEO-120.htm) · [原始论文](https://doi.org/10.1016/j.jrp.2014.05.003) · [译本信度与效度](https://ipip.ori.org/ChineseIPIP-120reliability.htm) · [IPIP 公共领域声明](https://ipip.ori.org/newPermission.htm)

正向题取选项原值，反向题以 `6 − 选项分值` 计分。每个侧面汇总四题，每个维度汇总六个侧面。普通话发布稿中的第 28、58、88 题对应开放性的 O6 侧面，计分键依次为正向、正向、反向。 [Johnson 计分键](https://ipip.ori.org/30FacetNEO-PI-RItems.htm) · [IPIP 计分说明](https://ipip.ori.org/newScoringInstructions.htm)

## 作答记录和共享

逐题答案保存在本机的应用数据中，应用在本地计算分数。Android 使用系统的免备份目录。OrionekoX 的导出备份也跳过作答记录。在量表页可删除本机答卷和对应的共享授权。

「允许 Agent 读取结果摘要」初始为关闭。选择开启并确认后，对话中的测评工具可读取本次答卷的五维原始分与计分范围。修订已完成的答卷时，应用使用原量表版本重算分数，并撤销先前的共享授权。
