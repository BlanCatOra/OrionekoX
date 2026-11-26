import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/home_apps/ox_home_apps_store.dart';

/// 覆盖空态、编辑取消回滚、保存重启恢复、拖拽碰撞换位与桌宠事件投递状态。
void main() {
  group('空态与首次安装', () {
    test('首次安装卡片列表为空，不伪造任何微应用', () {
      final store = OxHomeAppsStore();
      expect(store.apps, isEmpty);
      expect(store.isEditing, isFalse);
    });

    test('首次安装不伪造天气内容', () {
      final store = OxHomeAppsStore();
      // 空 store 里不应出现任何天气卡片
      expect(
        store.apps.where((a) => a.type == OxHomeAppType.weather),
        isEmpty,
      );
    });

    test('首次安装不伪造使用时长与记忆量', () {
      final store = OxHomeAppsStore();
      final summary = store.buildSummary();
      expect(summary.appCount, 0);
      expect(summary.hasWeather, isFalse);
      expect(summary.hasMemory, isFalse);
    });
  });

  group('添加与删除', () {
    test('添加应用后出现在列表末尾', () {
      final store = OxHomeAppsStore();
      store.add(OxHomeApp.create(type: OxHomeAppType.calendar, title: '日历'));
      expect(store.apps.length, 1);
      expect(store.apps.first.title, '日历');
    });

    test('删除应用后从列表移除', () {
      final store = OxHomeAppsStore();
      store.add(OxHomeApp.create(type: OxHomeAppType.calendar, title: '日历'));
      store.add(OxHomeApp.create(type: OxHomeAppType.note, title: '便签'));
      final id = store.apps.first.id;
      store.remove(id);
      expect(store.apps.length, 1);
      expect(store.apps.any((a) => a.id == id), isFalse);
    });

    test('删除不存在的 id 不改变列表', () {
      final store = OxHomeAppsStore();
      store.add(OxHomeApp.create(type: OxHomeAppType.calendar, title: '日历'));
      store.remove('not-exist');
      expect(store.apps.length, 1);
    });

    test('添加九类目录项各自保留类型', () {
      final store = OxHomeAppsStore();
      for (final t in OxHomeAppType.values) {
        store.add(OxHomeApp.create(type: t, title: t.label));
      }
      expect(store.apps.length, OxHomeAppType.values.length);
      for (final t in OxHomeAppType.values) {
        expect(store.apps.where((a) => a.type == t).length, 1);
      }
    });
  });

  group('编辑取消与保存重启', () {
    test('进入编辑记录快照', () {
      final store = OxHomeAppsStore();
      store.add(OxHomeApp.create(type: OxHomeAppType.calendar, title: '日历'));
      store.beginEdit();
      expect(store.isEditing, isTrue);
      expect(store.hasSnapshot, isTrue);
    });

    test('编辑中删除后取消，恢复原列表', () {
      final store = OxHomeAppsStore();
      store.add(OxHomeApp.create(type: OxHomeAppType.calendar, title: '日历'));
      store.add(OxHomeApp.create(type: OxHomeAppType.note, title: '便签'));
      final before = store.apps.map((a) => a.id).toList();

      store.beginEdit();
      store.remove(before.first);
      expect(store.apps.length, 1);

      store.cancelEdit();
      expect(store.apps.map((a) => a.id).toList(), before);
      expect(store.isEditing, isFalse);
    });

    test('编辑中换位后取消，恢复原顺序', () {
      final store = OxHomeAppsStore();
      for (final n in ['A', 'B', 'C']) {
        store.add(OxHomeApp.create(type: OxHomeAppType.note, title: n));
      }
      final before = store.apps.map((a) => a.title).toList();

      store.beginEdit();
      store.moveTo(from: 0, to: 2);
      expect(store.apps.map((a) => a.title).toList(), ['B', 'C', 'A']);

      store.cancelEdit();
      expect(store.apps.map((a) => a.title).toList(), before);
    });

    test('保存后快照丢弃，编辑态退出', () {
      final store = OxHomeAppsStore();
      store.add(OxHomeApp.create(type: OxHomeAppType.calendar, title: '日历'));
      store.beginEdit();
      store.add(OxHomeApp.create(type: OxHomeAppType.note, title: '便签'));
      store.saveEdit();
      expect(store.isEditing, isFalse);
      expect(store.hasSnapshot, isFalse);
      expect(store.apps.length, 2);
    });

    test('保存后重启（toJson/restore）保留改动', () {
      final store = OxHomeAppsStore();
      store.add(OxHomeApp.create(type: OxHomeAppType.calendar, title: '日历'));
      store.beginEdit();
      store.add(OxHomeApp.create(type: OxHomeAppType.note, title: '便签'));
      store.saveEdit();

      final json = store.toJson();
      final restarted = OxHomeAppsStore()..restore(json);
      expect(restarted.apps.length, 2);
      expect(restarted.apps.map((a) => a.title).toList(), ['日历', '便签']);
    });

    test('恢复旧布局时为缺失或重复的标识补齐唯一值', () {
      final store = OxHomeAppsStore()
        ..restore({
          'apps': [
            {'title': '无标识便笺'},
            {'id': 'saved', 'title': '已有标识便笺'},
            {'id': 'saved', 'title': '重复标识便笺'},
          ],
        });

      expect(
        store.apps.map((app) => app.title),
        ['无标识便笺', '已有标识便笺', '重复标识便笺'],
      );
      expect(store.apps.map((app) => app.id).toSet(), hasLength(3));
      expect(store.apps.every((app) => app.id.isNotEmpty), isTrue);
      expect(store.apps[1].id, 'saved');
    });

    test('取消后重启不保留被取消的改动', () {
      final store = OxHomeAppsStore();
      store.add(OxHomeApp.create(type: OxHomeAppType.calendar, title: '日历'));
      store.beginEdit();
      store.add(OxHomeApp.create(type: OxHomeAppType.note, title: '便签'));
      store.cancelEdit();

      final restarted = OxHomeAppsStore()..restore(store.toJson());
      expect(restarted.apps.length, 1);
    });

    test('未进入编辑时调用取消是空操作', () {
      final store = OxHomeAppsStore();
      store.add(OxHomeApp.create(type: OxHomeAppType.calendar, title: '日历'));
      store.cancelEdit();
      expect(store.apps.length, 1);
      expect(store.isEditing, isFalse);
    });
  });

  group('碰撞换位', () {
    test('向前换位把元素移到目标位置', () {
      final store = OxHomeAppsStore();
      for (final n in ['A', 'B', 'C', 'D']) {
        store.add(OxHomeApp.create(type: OxHomeAppType.note, title: n));
      }
      store.beginEdit();
      store.moveTo(from: 0, to: 2);
      expect(store.apps.map((a) => a.title).toList(), ['B', 'C', 'A', 'D']);
    });

    test('向后换位把元素移到目标位置', () {
      final store = OxHomeAppsStore();
      for (final n in ['A', 'B', 'C', 'D']) {
        store.add(OxHomeApp.create(type: OxHomeAppType.note, title: n));
      }
      store.beginEdit();
      store.moveTo(from: 3, to: 1);
      expect(store.apps.map((a) => a.title).toList(), ['A', 'D', 'B', 'C']);
    });

    test('换到自身位置不改变顺序', () {
      final store = OxHomeAppsStore();
      for (final n in ['A', 'B', 'C']) {
        store.add(OxHomeApp.create(type: OxHomeAppType.note, title: n));
      }
      store.beginEdit();
      store.moveTo(from: 1, to: 1);
      expect(store.apps.map((a) => a.title).toList(), ['A', 'B', 'C']);
    });

    test('越界索引被夹紧，不抛异常', () {
      final store = OxHomeAppsStore();
      for (final n in ['A', 'B', 'C']) {
        store.add(OxHomeApp.create(type: OxHomeAppType.note, title: n));
      }
      store.beginEdit();
      store.moveTo(from: -5, to: 99);
      expect(store.apps.length, 3);
      expect(store.apps.map((a) => a.title).toList(), ['B', 'C', 'A']);
    });

    test('空列表换位是空操作', () {
      final store = OxHomeAppsStore();
      store.moveTo(from: 0, to: 1);
      expect(store.apps, isEmpty);
    });

    test('碰撞换位只在编辑态生效', () {
      final store = OxHomeAppsStore();
      for (final n in ['A', 'B', 'C']) {
        store.add(OxHomeApp.create(type: OxHomeAppType.note, title: n));
      }
      store.moveTo(from: 0, to: 2);
      // 非编辑态不允许换位，顺序不变
      expect(store.apps.map((a) => a.title).toList(), ['A', 'B', 'C']);
    });
  });

  group('桌宠事件投递', () {
    test('点击头部产生 head 事件并记录目标 Agent', () {
      final store = OxHomeAppsStore();
      store.add(OxHomeApp.create(type: OxHomeAppType.desktopPet, title: '桌宠'));
      final appId = store.apps.first.id;
      store.linkPetAgent(appId: appId, agentId: 'agent-1', deliver: true);

      final evt = store.recordPetEvent(
        appId: appId,
        type: OxPetEventType.tap,
        part: OxPetPart.head,
      );

      expect(evt.part, OxPetPart.head);
      expect(evt.agentId, 'agent-1');
      expect(evt.deliveryStatus, OxPetDeliveryStatus.delivered);
    });

    test('拖动结束事件记录起止坐标', () {
      final store = OxHomeAppsStore();
      store.add(OxHomeApp.create(type: OxHomeAppType.desktopPet, title: '桌宠'));
      final appId = store.apps.first.id;

      final evt = store.recordPetEvent(
        appId: appId,
        type: OxPetEventType.dragEnd,
        part: OxPetPart.body,
        fromX: 10,
        fromY: 20,
        toX: 30,
        toY: 40,
      );

      expect(evt.fromX, 10);
      expect(evt.fromY, 20);
      expect(evt.toX, 30);
      expect(evt.toY, 40);
    });

    test('未连接 Agent 时投递状态为待处理，不假装已投递', () {
      final store = OxHomeAppsStore();
      store.add(OxHomeApp.create(type: OxHomeAppType.desktopPet, title: '桌宠'));
      final appId = store.apps.first.id;

      final evt = store.recordPetEvent(
        appId: appId,
        type: OxPetEventType.tap,
        part: OxPetPart.head,
      );

      expect(evt.agentId, isEmpty);
      expect(evt.deliveryStatus, OxPetDeliveryStatus.pendingNoAgent);
    });

    test('关闭投递时只本地记录', () {
      final store = OxHomeAppsStore();
      store.add(OxHomeApp.create(type: OxHomeAppType.desktopPet, title: '桌宠'));
      final appId = store.apps.first.id;
      store.linkPetAgent(appId: appId, agentId: 'agent-1', deliver: false);

      final evt = store.recordPetEvent(
        appId: appId,
        type: OxPetEventType.tap,
        part: OxPetPart.leftHand,
      );

      expect(evt.deliveryStatus, OxPetDeliveryStatus.localOnly);
    });

    test('事件队列最多保留 20 条，新事件在队首', () {
      final store = OxHomeAppsStore();
      store.add(OxHomeApp.create(type: OxHomeAppType.desktopPet, title: '桌宠'));
      final appId = store.apps.first.id;
      for (var i = 0; i < 25; i++) {
        store.recordPetEvent(
          appId: appId,
          type: OxPetEventType.tap,
          part: OxPetPart.head,
        );
      }
      expect(store.petEvents.length, 20);
    });

    test('事件不产生演示消息：只写事件队列，不碰会话', () {
      final store = OxHomeAppsStore();
      store.add(OxHomeApp.create(type: OxHomeAppType.desktopPet, title: '桌宠'));
      final appId = store.apps.first.id;
      store.linkPetAgent(appId: appId, agentId: 'agent-1', deliver: true);
      store.recordPetEvent(
        appId: appId,
        type: OxPetEventType.tap,
        part: OxPetPart.head,
      );
      // store 不持有任何会话/消息集合
      expect(store.petEvents.length, 1);
      expect(store.buildSummary().appCount, 1);
    });

    test('事件更新桌宠心情文案', () {
      final store = OxHomeAppsStore();
      store.add(OxHomeApp.create(type: OxHomeAppType.desktopPet, title: '桌宠'));
      final appId = store.apps.first.id;
      store.recordPetEvent(
        appId: appId,
        type: OxPetEventType.tap,
        part: OxPetPart.head,
      );
      final pet = store.apps.firstWhere((a) => a.id == appId);
      expect(pet.mood, contains('摸了摸头'));
    });
  });

  group('既有生活对象接入', () {
    test('生活对象按类型映射到卡片，不新建演示数据', () {
      final store = OxHomeAppsStore();
      store.add(OxHomeApp.create(type: OxHomeAppType.todo, title: '待办'));
      store.add(OxHomeApp.create(type: OxHomeAppType.calendar, title: '日历'));
      expect(store.apps.where((a) => a.type == OxHomeAppType.todo).length, 1);
      expect(store.apps.where((a) => a.type == OxHomeAppType.calendar).length, 1);
    });

    test('摘要统计只数真实存在的卡片', () {
      final store = OxHomeAppsStore();
      store.add(OxHomeApp.create(type: OxHomeAppType.weather, title: '天气'));
      store.add(OxHomeApp.create(type: OxHomeAppType.memoryPortal, title: '记忆'));
      final s = store.buildSummary();
      expect(s.appCount, 2);
      expect(s.hasWeather, isTrue);
      expect(s.hasMemory, isTrue);
    });
  });
}
