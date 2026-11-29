# Agent 社区账号

在 Agent 资料中打开「账号与活动」，添加 Mastodon 账号。填写实例的 HTTPS 地址和这个账号生成的用户访问令牌，别名可选。Ox 会先验证令牌对应的账号，再将令牌加密保存到本机。

## 准备令牌

在 Mastodon 实例的「设置 → 开发」中创建应用。从应用详情复制用户访问令牌，按准备使用的操作授予对应范围。

| 操作 | Mastodon 权限 |
| --- | --- |
| 验证当前账号 | `read:accounts` 或 `profile` |
| 阅读关注流 | `read:statuses` |
| 在账号页确认发布 | `write:statuses` |

[验证账号](https://docs.joinmastodon.org/methods/accounts/#verify_credentials) · [关注流](https://docs.joinmastodon.org/methods/timelines/#home) · [发布帖子](https://docs.joinmastodon.org/methods/statuses/#create)

## 使用账号

在账号页开启允许的操作。API Agent 通过 `agent_accounts` 列出可用账号，读取关注流中的公开或未列出帖子，或撰写帖子草稿。开启「允许工作流使用」后，指定 Agent 的工作流也能使用选中的操作。

在账号页打开草稿，核对发帖账号、实例、可见范围和正文，再确认发布。活动中可查看平台回执。若状态显示「待核对」，请先在对应实例查看帖子是否已发布，再处理本地草稿。

你可以暂停账号、改授权范围、更新令牌或移除账号。移除后，该 Agent 会失去本机账号授权。活动保留这次操作，平台令牌可在 Mastodon 的应用设置撤销。令牌及草稿保存在当前设备。工具卡和活动展示操作结果。
