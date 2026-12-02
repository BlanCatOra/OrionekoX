/// Harness 协议与会话适配器。
///
/// 对外只暴露服务门面、连接配置、事件与回调类型，以及附件清单。
/// 内部实现（解析器、会话存储、摘要）按需单独引用。
library;

export 'harness_attachment.dart' show OxHarnessAttachment, OxHarnessAttachmentsForRow;
export 'harness_event_row.dart' show OxHarnessEventRow;
export 'harness_continuations.dart'
    show
        OxHarnessContinuation,
        OxHarnessContinuationActivity,
        OxHarnessContinuationActivityStatus,
        OxHarnessContinuationAttachment,
        OxHarnessContinuationPage,
        OxHarnessReceivedAttachment;
export 'harness_native_sessions.dart' show OxNativeSessionEntry, OxNativeSessionPage, OxNativeSessionPreview, OxNativeMessage;
export 'harness_terminal.dart' show OxHarnessTerminalConflict, OxHarnessTerminalPreview;
export 'harness_digest.dart' show OxHarnessDigest, OxSha256;
export 'harness_ndjson.dart'
    show OxHarnessEventStream, OxHarnessStreamOutcome, OxNdjsonLineDecoder;
export 'harness_service.dart' show OxGuiBackupStatus, OxHarnessService;
export 'harness_sessions.dart'
    show
        OxHarnessConversation,
        OxHarnessConversationStore,
        OxHarnessFileConversationStore,
        OxHarnessMemoryConversationStore,
        OxHarnessPreparedTurn,
        OxHarnessSessions;
export 'harness_transport.dart'
    show OxHarnessTransport, OxGuiShare, OxGuiHistoryPage, OxGuiRecentMessage, OxGuiShareStatus,
        OxGuiShareAccessDenied, OxGuiConnectionInterrupted, OxGuiAttachmentCopy, oxGuiRecentMessageLimit, oxGuiRecentMessageBytes, oxGuiRecentWireBytes,
        OxGuiActivitySnapshot, OxGuiActivityTurn, OxGuiActivityStatus, OxGuiActivityUnsupported, OxGuiApprovalOrigin,
        OxWatchCode, OxWatchEvent, OxWatchEventKind, OxWatchException;
export 'harness_types.dart';
