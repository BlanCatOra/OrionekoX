import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_vision_cache.dart';

void main() {
  test('图片索引按可见原件排序，重新打开后可用，移除后清除', () async {
    final dir = await Directory.systemTemp.createTemp('workspace-vision-test-');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/images.sqlite';
    final cache = OxWorkspaceVisionCache(path);
    const stamp = (modified: 16, changed: 28);
    await cache.save('image-a', stamp, Float32List.fromList([0.8, 0.6]));
    await cache.save('image-b', stamp, Float32List.fromList([1, 0]));
    await cache.save('image-c', stamp, Float32List.fromList([0.1, 0.995]));
    await cache.save('image-other-agent', stamp, Float32List.fromList([1, 0]));

    final reopened = OxWorkspaceVisionCache(path);
    final query = Float32List.fromList([1, 0]);
    final visible = {'image-a', 'image-b', 'image-c'};
    final words = await reopened.search(visible, query, image: false);
    expect(words.map((hit) => hit.digest), ['image-b', 'image-a', 'image-c']);
    final picture = await reopened.search(visible, query, image: true);
    expect(picture.map((hit) => hit.digest), ['image-b', 'image-a']);
    expect(picture.first.stamp, stamp);

    final afterRemoval = await reopened.reconcile({'image-a', 'image-c'});
    expect(afterRemoval, {'image-a': stamp, 'image-c': stamp});
    expect(
      await reopened.search(
        {'image-b', 'image-other-agent'},
        query,
        image: false,
      ),
      isEmpty,
    );
    await reopened.clear();
    expect(await reopened.search(visible, query, image: false), isEmpty);
  });
}
