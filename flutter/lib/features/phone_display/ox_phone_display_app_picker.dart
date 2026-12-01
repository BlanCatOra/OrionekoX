part of 'ox_phone_display_page.dart';

class _PhoneDisplayAppPicker extends StatefulWidget {
  const _PhoneDisplayAppPicker({
    required this.loadApps,
    required this.loadIcon,
    this.selectedComponent,
    this.openedComponents = const {},
  });

  final Future<List<OxPhoneDisplayApp>> Function() loadApps;
  final Future<Uint8List?> Function(String) loadIcon;
  final String? selectedComponent;
  final Set<String> openedComponents;

  @override
  State<_PhoneDisplayAppPicker> createState() => _PhoneDisplayAppPickerState();
}

class _PhoneDisplayAppPickerState extends State<_PhoneDisplayAppPicker> {
  late Future<List<OxPhoneDisplayApp>> _apps;
  final _scroll = ScrollController();
  final _icons = <String, Future<Uint8List?>>{};
  String _query = '';

  @override
  void initState() {
    super.initState();
    _apps = widget.loadApps();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  String _indexFor(OxPhoneDisplayApp app) {
    if (app.index.isNotEmpty) return app.index;
    final first = app.label.characters.firstOrNull?.toUpperCase() ?? '#';
    return RegExp(r'^[A-Z]$').hasMatch(first) ? first : '#';
  }

  Widget _appIcon(OxPhoneDisplayApp app) => FutureBuilder<Uint8List?>(
    future: _icons.putIfAbsent(app.component, () => widget.loadIcon(app.component)),
    builder: (context, snapshot) {
      final bytes = snapshot.data;
      final icon = bytes == null
          ? const Icon(Icons.apps_rounded, size: 23)
          : Image.memory(bytes, fit: BoxFit.contain, width: 36, height: 36);
      return SizedBox.square(
        dimension: 36,
        child: ClipRRect(borderRadius: BorderRadius.circular(9), child: icon),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final tokens = OxThemeScope.of(context);
    return FutureBuilder<List<OxPhoneDisplayApp>>(
      future: _apps,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const OxLoadingState(title: '正在读取本机应用');
        }
        if (snapshot.error case final error?) {
          return OxErrorState(
            whatHappened: '无法读取本机应用',
            howToFix: _displayError(error, '请重试。'),
            onRetry: () => setState(() => _apps = widget.loadApps()),
          );
        }
        final installed = snapshot.requireData;
        if (installed.isEmpty) {
          return Padding(
            padding: EdgeInsets.all(tokens.spacing.lg),
            child: Text('没有可在副屏打开的应用。', style: tokens.typography.bodyMuted),
          );
        }
        final matches = installed
            .where(
              (app) =>
                  app.label.toLowerCase().contains(_query) ||
                  app.packageName.toLowerCase().contains(_query),
            )
            .toList()
          ..sort((a, b) {
            String bucket(OxPhoneDisplayApp app) => _indexFor(app) == '#' ? 'ZZ' : _indexFor(app);
            final index = bucket(a).compareTo(bucket(b));
            return index == 0 ? a.label.toLowerCase().compareTo(b.label.toLowerCase()) : index;
          });
        final labelCounts = <String, int>{};
        final jump = <String, int>{};
        for (final (index, app) in matches.indexed) {
          jump.putIfAbsent(_indexFor(app), () => index);
          labelCounts.update(
            app.label,
            (value) => value + 1,
            ifAbsent: () => 1,
          );
        }
        final extent = math.max(
          58.0,
          MediaQuery.textScalerOf(context).scale(15) * 2.55 + 18,
        );
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OxTextField(
              hint: '搜索应用',
              semanticLabel: '搜索应用',
              prefixIcon: Icons.search_rounded,
              onChanged: (value) {
                if (_scroll.hasClients) _scroll.jumpTo(0);
                setState(() => _query = value.trim().toLowerCase());
              },
            ),
            SizedBox(height: tokens.spacing.sm),
            if (matches.isEmpty)
              Padding(
                padding: EdgeInsets.all(tokens.spacing.lg),
                child: Text('未找到匹配的应用。', style: tokens.typography.bodyMuted),
              )
            else
              Flexible(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: ListView.builder(
                        controller: _scroll,
                        padding: EdgeInsets.zero,
                        itemExtent: extent,
                        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                        itemCount: matches.length,
                        itemBuilder: (context, index) {
                          final app = matches[index];
                          final selected = app.component == widget.selectedComponent;
                          return OxListTile(
                            key: ValueKey(app.component),
                            title: app.label,
                            leading: _appIcon(app),
                            subtitle: (labelCounts[app.label] ?? 0) > 1
                                ? app.packageName
                                : widget.openedComponents.contains(app.component) ? '已打开' : null,
                            matchQuery: _query,
                            selected: selected,
                            trailing: selected ? const Icon(Icons.check_rounded) : null,
                            showDivider: index < matches.length - 1,
                            onTap: () => Navigator.of(context).pop(app),
                          );
                        },
                      ),
                    ),
                    if (_query.isEmpty && jump.length > 1)
                      SizedBox(
                        width: 34,
                        child: ListView(
                          padding: EdgeInsets.zero,
                          children: [
                            for (final letter in jump.keys)
                              TextButton(
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(34, 28),
                                  padding: EdgeInsets.zero,
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                ),
                                onPressed: () {
                                  if (!_scroll.hasClients) return;
                                  _scroll.jumpTo(
                                    (jump[letter]! * extent)
                                        .clamp(0.0, _scroll.position.maxScrollExtent),
                                  );
                                },
                                child: Text(letter, style: tokens.typography.label),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}
