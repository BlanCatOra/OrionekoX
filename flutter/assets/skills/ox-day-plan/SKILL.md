---
name: ox-day-plan
description: 整理近期安排、任务和截止时间，按用户指示更新 OrionekoX 待办与提醒。
metadata:
  version: "1.0"
---

# 行程与待办

1. 先确认日期、时间和时区。用 `desk_list` 核对现有安排和任务。
2. 按时间顺序整理已约定事项。把需要用户选择的时间和无截止时间的任务单列。每项写一个明确动作。
3. 需要确定优先级或时间时，用 `ask_user_question` 问一组具体选项。
4. 需要加入待办的事项用 `desk_todo_add` 写入对应清单。要求提醒时，用 `schedule_reminder` 提交时间和提醒内容，在确认回执到达后呈现结果。
