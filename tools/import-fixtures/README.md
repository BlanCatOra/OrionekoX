# 备份导入测试样本

两个 ZIP 都使用合成数据。Kelivo 样本包含助手列表、会话清单和 10 条消息。RikkaHub 样本包含设置、两个会话和 6 条 SQLite 消息。测试会核对助手归属、重复导入和会话刷新。

```sh
cd flutter
flutter test --no-pub test/data_migration/ox_external_backup_import_test.dart
```
