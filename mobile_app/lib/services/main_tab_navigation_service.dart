class MainTabNavigationService {
  static void Function(int index)? _selectTab;
  static Future<void> Function({
    required int conversationId,
    required int messageId,
    required DateTime createdAt,
  })?
  _openMessage;

  static void bind(void Function(int index) callback) => _selectTab = callback;
  static void bindMessageOpener(
    Future<void> Function({
      required int conversationId,
      required int messageId,
      required DateTime createdAt,
    })
    callback,
  ) => _openMessage = callback;
  static void unbind() {
    _selectTab = null;
    _openMessage = null;
  }

  static void openHome() => _selectTab?.call(0);
  static void openChats() => _selectTab?.call(1);
  static Future<void> openMessage({
    required int conversationId,
    required int messageId,
    required DateTime createdAt,
  }) async => await _openMessage?.call(
    conversationId: conversationId,
    messageId: messageId,
    createdAt: createdAt,
  );
}
