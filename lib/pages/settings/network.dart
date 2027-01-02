part of 'settings_page.dart';

class NetworkSettings extends StatelessWidget {
  const NetworkSettings({super.key});

  Future<void> _requestAuthorization(BuildContext context, bool next) async {
    if (next) {
      final auth = LocalAuthentication();
      final canAuthenticateWithBiometrics = await auth.canCheckBiometrics;
      final canAuthenticate =
          canAuthenticateWithBiometrics || await auth.isDeviceSupported();
      if (!canAuthenticate) {
        if (context.mounted) {
          context.showMessage(message: 'Biometrics not supported'.tl);
        }
        return;
      }
    }
    appdata.settings['authorizationRequired'] = next;
    unawaited(appdata.saveData());
  }

  @override
  Widget build(BuildContext context) {
    final category = SettingsRegistry.categoryById['network']!;
    final builders = <String, SettingsEntryBuilder>{
      'network.proxy': (context, entry) => ListenableBuilder(
        listenable: appdata.settings.listenKeys(['proxy']),
        builder: (context, _) => SettingsNavigationTile(
          title: entry.titleKey.tl,
          subtitle: entry.subtitleKey?.tl,
          trailingText: _proxyLabel(appdata.settings['proxy']?.toString()),
          onTap: () => openSettingsSubpage(
            context,
            'network.proxy',
            (_) => const ProxySettingsPage(),
          ),
        ),
      ),
      'network.dns': (context, entry) => SettingsNavigationTile(
        title: entry.titleKey.tl,
        subtitle: entry.subtitleKey?.tl,
        onTap: () => openSettingsSubpage(
          context,
          'network.dns',
          (_) => const DnsOverridesPage(),
        ),
      ),
      'network.auth': (context, entry) => ListenableBuilder(
        listenable: appdata.settings.listenKeys(['authorizationRequired']),
        builder: (context, _) {
          final enabled = appdata.settings['authorizationRequired'] == true;
          return SettingsSwitchTile(
            title: entry.titleKey.tl,
            help: entry.helpKey?.tl,
            value: enabled,
            showReset: false,
            onChanged: (next) {
              unawaited(_requestAuthorization(context, next));
            },
          );
        },
      ),
      'network.ignoreCert': (context, entry) => SettingsSwitchTile(
        title: entry.titleKey.tl,
        help: entry.helpKey?.tl,
        binding: _entryBinding(entry),
        confirm: (next) async {
          if (!next) return true;
          return confirmSettingAction(
            context: context,
            title: 'Ignore Certificate Errors'.tl,
            content:
                'Disabling certificate verification exposes your network traffic to interception. Only enable this on a trusted network or for a server you control.'
                    .tl,
            confirmText: 'Enable',
            destructive: true,
          );
        },
      ),
    };
    return SettingsCategoryView(category: category, builders: builders);
  }
}

String? _proxyLabel(String? proxy) {
  if (proxy == 'direct') return 'Direct'.tl;
  if (proxy == 'system' || proxy == null || proxy.isEmpty) {
    return 'System'.tl;
  }
  return 'Manual'.tl;
}

class ProxySettingsPage extends StatefulWidget {
  const ProxySettingsPage({super.key});

  @override
  State<ProxySettingsPage> createState() => _ProxySettingsPageState();
}

class _ProxySettingsPageState extends State<ProxySettingsPage>
    with _UnsavedSettingsGuard<ProxySettingsPage> {
  String type = '';
  String host = '';
  String port = '';
  String username = '';
  String password = '';

  late final TextEditingController _hostController;
  late final TextEditingController _portController;
  late final TextEditingController _usernameController;
  late final TextEditingController _passwordController;

  final formKey = GlobalKey<FormState>();

  String toProxyStr() {
    if (type == 'direct') {
      return 'direct';
    } else if (type == 'system') {
      return 'system';
    }
    var res = '';
    if (username.isNotEmpty) {
      res += username;
      if (password.isNotEmpty) {
        res += ':$password';
      }
      res += '@';
    }
    res += host;
    if (port.isNotEmpty) {
      res += ':$port';
    }
    return res;
  }

  void parseProxyString(String proxy) {
    if (proxy == 'direct') {
      type = 'direct';
      return;
    } else if (proxy == 'system') {
      type = 'system';
      return;
    }
    type = 'manual';
    var parts = proxy.split('@');
    if (parts.length == 2) {
      var auth = parts[0].split(':');
      if (auth.length == 2) {
        username = auth[0];
        password = auth[1];
      }
      parts = parts[1].split(':');
      if (parts.length == 2) {
        host = parts[0];
        port = parts[1];
      }
    } else {
      parts = proxy.split(':');
      if (parts.length == 2) {
        host = parts[0];
        port = parts[1];
      }
    }
  }

  @override
  void initState() {
    super.initState();
    parseProxyString(appdata.settings['proxy'].toString());
    _hostController = TextEditingController(text: host);
    _portController = TextEditingController(text: port);
    _usernameController = TextEditingController(text: username);
    _passwordController = TextEditingController(text: password);
  }

  @override
  void dispose() {
    _hostController.dispose();
    _portController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: Appbar(title: Text('Proxy'.tl)),
      body: SmoothScrollProvider(
        builder: (context, controller, physics) => SingleChildScrollView(
          controller: controller,
          physics: physics,
          padding: context.pagePadding,
          child: RadioGroup<String>(
            groupValue: type,
            onChanged: (v) {
              setState(() {
                type = v ?? type;
              });
              if (type != 'manual') {
                appdata.settings['proxy'] = toProxyStr();
                unawaited(appdata.saveData());
                _dirty = false;
              }
            },
            child: Column(
              children: [
                RadioListTile<String>(
                  contentPadding: EdgeInsets.zero,
                  title: Text('Direct'.tl),
                  value: 'direct',
                ),
                RadioListTile<String>(
                  contentPadding: EdgeInsets.zero,
                  title: Text('System'.tl),
                  value: 'system',
                ),
                RadioListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('Manual'.tl),
                  value: 'manual',
                ),
                if (type == 'manual') buildManualProxy(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget buildManualProxy() {
    return Form(
      key: formKey,
      child: Column(
        children: [
          TextFormField(
            contextMenuBuilder: appTextSelectionContextMenuBuilder,
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              labelText: 'Host'.tl,
            ),
            controller: _hostController,
            onChanged: (v) {
              host = v;
              _dirty = true;
            },
            validator: (v) {
              if (v?.isEmpty ?? false) {
                return 'Host cannot be empty'.tl;
              }
              return null;
            },
          ),
          const SizedBox(height: 8),
          TextFormField(
            contextMenuBuilder: appTextSelectionContextMenuBuilder,
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              labelText: 'Port'.tl,
            ),
            controller: _portController,
            onChanged: (v) {
              port = v;
              _dirty = true;
            },
            validator: (v) {
              if (v?.isEmpty ?? true) {
                return null;
              }
              if (int.tryParse(v!) == null) {
                return 'Port must be a number'.tl;
              }
              return null;
            },
          ),
          const SizedBox(height: 8),
          TextFormField(
            contextMenuBuilder: appTextSelectionContextMenuBuilder,
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              labelText: 'Username'.tl,
            ),
            controller: _usernameController,
            onChanged: (v) {
              username = v;
              _dirty = true;
            },
            validator: (v) {
              if ((v?.isEmpty ?? false) && password.isNotEmpty) {
                return 'Username cannot be empty'.tl;
              }
              return null;
            },
          ),
          const SizedBox(height: 8),
          TextFormField(
            contextMenuBuilder: appTextSelectionContextMenuBuilder,
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              labelText: 'Password'.tl,
            ),
            controller: _passwordController,
            onChanged: (v) {
              password = v;
              _dirty = true;
            },
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () {
              if (formKey.currentState?.validate() ?? false) {
                appdata.settings['proxy'] = toProxyStr();
                unawaited(appdata.saveData());
                _dirty = false;
                closeSettingsSubpage(context);
              }
            },
            child: Text('Save'.tl),
          ),
        ],
      ),
    ).paddingTop(8);
  }
}

class DnsOverridesPage extends StatefulWidget {
  const DnsOverridesPage({super.key});

  @override
  State<DnsOverridesPage> createState() => _DnsOverridesPageState();
}

class _DnsOverridesPageState extends State<DnsOverridesPage>
    with _UnsavedSettingsGuard<DnsOverridesPage> {
  final overrides = <(TextEditingController, TextEditingController)>[];

  @override
  void initState() {
    super.initState();
    final stored = appdata.settings['dnsOverrides'];
    if (stored is Map) {
      for (var entry in stored.entries) {
        if (entry.key is String && entry.value is String) {
          overrides.add((
            TextEditingController(text: entry.key),
            TextEditingController(text: entry.value),
          ));
        }
      }
    }
  }

  @override
  void dispose() {
    for (final entry in overrides) {
      entry.$1.dispose();
      entry.$2.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    var map = <String, String>{};
    for (var entry in overrides) {
      map[entry.$1.text] = entry.$2.text;
    }
    appdata.settings['dnsOverrides'] = map;
    await appdata.saveData();
    JsEngine().resetDio();
    _dirty = false;
    if (mounted) context.showMessage(message: 'Saved'.tl);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: Appbar(
        title: Text('DNS Overrides'.tl),
        actions: [TextButton(onPressed: _save, child: Text('Save'.tl))],
      ),
      body: SmoothScrollProvider(
        builder: (context, controller, physics) => SingleChildScrollView(
          controller: controller,
          physics: physics,
          padding: context.pagePadding,
          child: Column(
            children: [
              SettingsGroupCard(
                children: [
                  SettingsSwitchTile(
                    title: 'Enable DNS Overrides'.tl,
                    binding: const SettingBinding(key: 'enableDnsOverrides'),
                  ),
                  SettingsSwitchTile(
                    title: 'Server Name Indication'.tl,
                    binding: const SettingBinding(key: 'sni'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              for (var i = 0; i < overrides.length; i++) buildOverride(i),
              TextButton.icon(
                onPressed: () {
                  setState(() {
                    _dirty = true;
                    overrides.add((
                      TextEditingController(),
                      TextEditingController(),
                    ));
                  });
                },
                icon: const Icon(Icons.add),
                label: Text('Add'.tl),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget buildOverride(int index) {
    var entry = overrides[index];
    return Container(
      key: ValueKey(index),
      constraints: const BoxConstraints(minHeight: 48),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: context.colorScheme.surfaceContainerLow,
        borderRadius: AppRadius.lgAll,
        border: Border.all(
          color: context.colorScheme.outlineVariant,
          width: AppStroke.hairline,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              contextMenuBuilder: appTextSelectionContextMenuBuilder,
              decoration: InputDecoration(
                border: InputBorder.none,
                filled: false,
                hintText: 'Domain'.tl,
              ).borderless,
              controller: entry.$1,
              onChanged: (_) => _dirty = true,
            ).paddingHorizontal(8),
          ),
          Container(width: 1, color: context.colorScheme.outlineVariant),
          Expanded(
            child: TextField(
              contextMenuBuilder: appTextSelectionContextMenuBuilder,
              decoration: InputDecoration(
                border: InputBorder.none,
                filled: false,
                hintText: 'IP'.tl,
              ).borderless,
              controller: entry.$2,
              onChanged: (_) => _dirty = true,
            ).paddingHorizontal(8),
          ),
          Container(width: 1, color: context.colorScheme.outlineVariant),
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Delete'.tl,
            onPressed: () {
              setState(() {
                _dirty = true;
                final removed = overrides.removeAt(index);
                removed.$1.dispose();
                removed.$2.dispose();
              });
            },
          ),
        ],
      ),
    );
  }
}
