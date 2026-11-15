import 'package:material_ui/material_ui.dart';

import '../chat_page.dart';
import 'message_row.dart';

class GlassMessageList extends StatelessWidget {
  const GlassMessageList({
    super.key,
    required this.scrollController,
    required this.topInset,
    required this.messages,
    required this.streamingNotifier,
    required this.isStreaming,
    required this.onApprove,
    required this.onReject,
  });

  final ScrollController scrollController;
  final double topInset;
  final List<GlassChatMessage> messages;
  final ValueNotifier<GlassChatMessage>? streamingNotifier;
  final bool isStreaming;
  final ValueChanged<String> onApprove;
  final ValueChanged<String> onReject;

  @override
  Widget build(BuildContext context) {
    final bottomPadding = 112.0 + MediaQuery.paddingOf(context).bottom;
    final Map<String, int> indexMap = <String, int>{
      for (int i = 0; i < messages.length; i++) messages[i].id: i,
    };

    return CustomScrollView(
      controller: scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPadding(padding: EdgeInsets.only(top: topInset)),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final message = messages[index];
                final isLast = index == messages.length - 1;
                if (isLast && isStreaming && streamingNotifier != null) {
                  return ValueListenableBuilder<GlassChatMessage>(
                    key: ValueKey<String>(message.id),
                    valueListenable: streamingNotifier!,
                    builder: (context, liveMsg, _) {
                      return RepaintBoundary(
                        child: GlassMessageRow(
                          message: liveMsg,
                          isStreaming: true,
                          onApprove: onApprove,
                          onReject: onReject,
                        ),
                      );
                    },
                  );
                }

                return RepaintBoundary(
                  key: ValueKey<String>(message.id),
                  child: GlassMessageRow(
                    message: message,
                    isStreaming: false,
                    onApprove: onApprove,
                    onReject: onReject,
                  ),
                );
              },
              childCount: messages.length,
              findChildIndexCallback: (Key key) {
                if (key is ValueKey<String>) {
                  return indexMap[key.value];
                }
                return null;
              },
            ),
          ),
        ),
        SliverPadding(padding: EdgeInsets.only(bottom: bottomPadding)),
      ],
    );
  }
}
