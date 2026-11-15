import 'package:material_ui/material_ui.dart';

import '../chat_page.dart';
import 'message_row.dart';

class PaperMessageList extends StatelessWidget {
  const PaperMessageList({
    super.key,
    required this.scrollController,
    required this.messages,
    required this.streamingNotifier,
    required this.isStreaming,
    required this.onApprove,
    required this.onReject,
  });

  final ScrollController scrollController;
  final List<PaperChatMessage> messages;
  final ValueNotifier<PaperChatMessage>? streamingNotifier;
  final bool isStreaming;
  final ValueChanged<String> onApprove;
  final ValueChanged<String> onReject;

  @override
  Widget build(BuildContext context) {
    final Map<String, int> indexMap = <String, int>{
      for (int i = 0; i < messages.length; i++) messages[i].id: i,
    };

    return CustomScrollView(
      controller: scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        const SliverPadding(padding: EdgeInsets.only(top: 16)),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final message = messages[index];
                final isLast = index == messages.length - 1;
                if (isLast && isStreaming && streamingNotifier != null) {
                  return ValueListenableBuilder<PaperChatMessage>(
                    key: ValueKey<String>(message.id),
                    valueListenable: streamingNotifier!,
                    builder: (context, liveMsg, _) {
                      return RepaintBoundary(
                        child: PaperMessageRow(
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
                  child: PaperMessageRow(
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
        const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
      ],
    );
  }
}
