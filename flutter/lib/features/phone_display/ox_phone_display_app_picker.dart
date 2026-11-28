part of 'ox_phone_display_page.dart';

class _PhoneDisplayAppPicker extends StatefulWidget {
  const _PhoneDisplayAppPicker({
    required this.loadApps,
    this.selectedComponent,
    this.openedComponents = const {},
  });

  final Future<List<OxPhoneDisplayApp>> Function() loadApps;
  final String? selectedComponent;
  final Set<String> openedComponents;

  @override
  State<_PhoneDisplayAppPicker> createState() => _PhoneDisplayAppPickerState();
}

class _PhoneDisplayAppPickerState extends State<_PhoneDisplayAppPicker> {
  late Future<List<OxPhoneDisplayApp>> _apps;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _apps = widget.loadApps();
  }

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
        final filtered = installed
            .where(
              (app) =>
                  app.label.toLowerCase().contains(_query) ||
                  app.packageName.toLowerCase().contains(_query),
            )
            .toList();
        final matches = [
          ...filtered.where(
            (app) => widget.openedComponents.contains(app.component),
          ),
          ...filtered.where(
            (app) => !widget.openedComponents.contains(app.component),
          ),
        ];
        final selected = matches.indexWhere(
          (app) => app.component == widget.selectedComponent,
        );
        if (selected > 0) matches.insert(0, matches.removeAt(selected));
        final labelCounts = <String, int>{};
        for (final app in matches) {
          labelCounts.update(
            app.label,
            (value) => value + 1,
            ifAbsent: () => 1,
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OxTextField(
              hint: '搜索应用',
              semanticLabel: '搜索应用',
              prefixIcon: Icons.search_rounded,
              onChanged: (value) =>
                  setState(() => _query = value.trim().toLowerCase()),
            ),
            SizedBox(height: tokens.spacing.sm),
            if (matches.isEmpty)
              Padding(
                padding: EdgeInsets.all(tokens.spacing.lg),
                child: Text('未找到匹配的应用。', style: tokens.typography.bodyMuted),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  itemCount: matches.length,
                  itemBuilder: (context, index) {
                    final app = matches[index];
                    return OxListTile(
                      key: ValueKey(app.component),
                      title: app.label,
                      subtitle: (labelCounts[app.label] ?? 0) > 1
                          ? app.packageName
                          : null,
                      matchQuery: _query,
                      selected: index == 0 && selected >= 0,
                      trailing: index == 0 && selected >= 0
                          ? const Icon(Icons.check_rounded)
                          : null,
                      showDivider: index < matches.length - 1,
                      onTap: () => Navigator.of(context).pop(app),
                    );
                  },
                ),
              ),
          ],
        );
      },
    );
  }
}
