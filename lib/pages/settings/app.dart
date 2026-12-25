part of 'settings_page.dart';

void _showWebdavConfigQrCodeDialog(
  BuildContext context,
  _WebdavQrConfig config,
) {
  var data = config.toQrData();
  showAppDialog(
    context: context,
    builder: (context) {
      return ContentDialog(
        title: "WebDAV config QR code".tl,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              "Scan this QR code on another device to import the WebDAV configuration."
                  .tl,
            ).paddingHorizontal(16),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
              ),
              child: QrImageView(
                data: data,
                version: QrVersions.auto,
                size: math.min(context.width - 96, 280),
                backgroundColor: Colors.white,
                errorCorrectionLevel: QrErrorCorrectLevel.M,
              ),
            ).toCenter(),
            const SizedBox(height: 12),
            Text(
              "The QR code contains your WebDAV password. Only show it to trusted devices."
                  .tl,
              style: ts.s14,
            ).paddingHorizontal(16),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: data));
              context.showMessage(message: "Copied to clipboard".tl);
            },
            child: Text("Copy".tl),
          ),
          TextButton(onPressed: context.pop, child: Text("Close".tl)),
        ],
      );
    },
  );
}

class _WebdavQrConfig {
  const _WebdavQrConfig({
    required this.url,
    required this.user,
    required this.pass,
    required this.disableSync,
    required this.autoSync,
  });

  static const _type = "venera.webdav";
  static const _version = 1;

  final String url;
  final String user;
  final String pass;
  final String disableSync;
  final bool autoSync;

  bool get isValid => url.trim().isNotEmpty;

  factory _WebdavQrConfig.fromFields({
    required String url,
    required String user,
    required String pass,
    required String disableSync,
    required bool autoSync,
  }) {
    return _WebdavQrConfig(
      url: url,
      user: user,
      pass: pass,
      disableSync: disableSync,
      autoSync: autoSync,
    );
  }

  String toQrData() {
    return jsonEncode({
      "type": _type,
      "version": _version,
      "webdav": {
        "url": url,
        "user": user,
        "pass": pass,
        "autoSync": autoSync,
        "disableSyncFields": disableSync,
      },
    });
  }

  static _WebdavQrConfig? tryParse(String data) {
    try {
      var json = jsonDecode(data);
      if (json is! Map ||
          json["type"] != _type ||
          json["version"] != _version ||
          json["webdav"] is! Map) {
        return null;
      }
      var webdav = json["webdav"] as Map;
      var url = webdav["url"];
      var user = webdav["user"];
      var pass = webdav["pass"];
      if (url is! String || user is! String || pass is! String) {
        return null;
      }
      var disableSync = webdav["disableSyncFields"];
      var autoSync = webdav["autoSync"];
      return _WebdavQrConfig(
        url: url,
        user: user,
        pass: pass,
        disableSync: disableSync is String ? disableSync : "",
        autoSync: autoSync is bool ? autoSync : true,
      );
    } catch (_) {
      return null;
    }
  }
}

class _WebdavQrScannerPage extends StatefulWidget {
  const _WebdavQrScannerPage();

  @override
  State<_WebdavQrScannerPage> createState() => _WebdavQrScannerPageState();
}

class _WebdavQrScannerPageState extends State<_WebdavQrScannerPage> {
  final controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );

  bool handled = false;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void handleDetect(BarcodeCapture capture) {
    if (handled) {
      return;
    }
    for (var barcode in capture.barcodes) {
      var data = barcode.rawValue;
      if (data == null) {
        continue;
      }
      var config = _WebdavQrConfig.tryParse(data);
      if (config == null || !config.isValid) {
        context.showMessage(message: "Invalid WebDAV config QR code.".tl);
        continue;
      }
      handled = true;
      controller.stop();
      context.pop(config);
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: Appbar(title: Text("Scan WebDAV config QR code".tl)),
      body: Stack(
        children: [
          MobileScanner(
            controller: controller,
            onDetect: handleDetect,
            onDetectError: (error, stackTrace) {
              context.showMessage(message: error.toString());
            },
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              color: Colors.black.withValues(alpha: 0.6),
              child: Text(
                "Point the camera at a Venera WebDAV config QR code.".tl,
                style: const TextStyle(color: Colors.white),
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class LogsPage extends StatefulWidget {
  const LogsPage({super.key});

  @override
  State<LogsPage> createState() => _LogsPageState();
}

class _LogsPageState extends State<LogsPage> {
  String logLevelToShow = "all";

  @override
  Widget build(BuildContext context) {
    var logToShow = logLevelToShow == "all"
        ? Log.logs
        : Log.logs.where((log) => log.level.name == logLevelToShow).toList();
    return Scaffold(
      appBar: Appbar(
        title: Text("Logs".tl),
        actions: [
          Tooltip(
            message: "Filter".tl,
            child: IconButton(
              onPressed: () => setState(() {
                final RelativeRect position = RelativeRect.fromLTRB(
                  MediaQuery.of(context).size.width,
                  MediaQuery.of(context).padding.top + kToolbarHeight,
                  0.0,
                  0.0,
                );
                showMenu(
                  context: context,
                  position: position,
                  popUpAnimationStyle: AppMotion.standardStyleFor(context),
                  items: [
                    PopupMenuItem(
                      child: Text("All".tl),
                      onTap: () => setState(() => logLevelToShow = "all"),
                    ),
                    PopupMenuItem(
                      child: Text("Info".tl),
                      onTap: () => setState(() => logLevelToShow = "info"),
                    ),
                    PopupMenuItem(
                      child: Text("Warning".tl),
                      onTap: () => setState(() => logLevelToShow = "warning"),
                    ),
                    PopupMenuItem(
                      child: Text("Error".tl),
                      onTap: () => setState(() => logLevelToShow = "error"),
                    ),
                  ],
                );
              }),
              icon: const Icon(Icons.filter_list_outlined),
            ),
          ),
          Tooltip(
            message: "More".tl,
            child: IconButton(
              onPressed: () => setState(() {
                final RelativeRect position = RelativeRect.fromLTRB(
                  MediaQuery.of(context).size.width,
                  MediaQuery.of(context).padding.top + kToolbarHeight,
                  0.0,
                  0.0,
                );
                showMenu(
                  context: context,
                  position: position,
                  popUpAnimationStyle: AppMotion.standardStyleFor(context),
                  items: [
                    PopupMenuItem(
                      child: Text("Clear".tl),
                      onTap: () => setState(() => Log.clear()),
                    ),
                    PopupMenuItem(
                      child: Text("Disable Length Limitation".tl),
                      onTap: () {
                        Log.ignoreLimitation = true;
                        context.showMessage(
                          message: "Only valid for this run".tl,
                        );
                      },
                    ),
                    PopupMenuItem(
                      child: Text("Export".tl),
                      onTap: () => saveLog(Log().toString()),
                    ),
                  ],
                );
              }),
              icon: const Icon(Icons.more_horiz),
            ),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final inset = settingsContentSideInset(constraints.maxWidth);
          return SmoothScrollProvider(
            builder: (context, controller, physics) => ListView.builder(
              reverse: true,
              controller: controller,
              physics: physics,
              padding: EdgeInsets.symmetric(horizontal: inset),
              itemCount: logToShow.length,
              itemBuilder: (context, index) {
                index = logToShow.length - index - 1;
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: SelectionArea(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              decoration: BoxDecoration(
                                color: Theme.of(
                                  context,
                                ).colorScheme.surfaceContainerHighest,
                                borderRadius: const BorderRadius.all(
                                  Radius.circular(16),
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(5, 0, 5, 1),
                                child: Text(logToShow[index].title),
                              ),
                            ),
                            const SizedBox(width: 3),
                            Container(
                              decoration: BoxDecoration(
                                color: [
                                  Theme.of(context).colorScheme.error,
                                  Theme.of(context).colorScheme.errorContainer,
                                  Theme.of(
                                    context,
                                  ).colorScheme.primaryContainer,
                                ][logToShow[index].level.index],
                                borderRadius: const BorderRadius.all(
                                  Radius.circular(16),
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(5, 0, 5, 1),
                                child: Text(
                                  logToShow[index].level.name,
                                  style: TextStyle(
                                    color: logToShow[index].level.index == 0
                                        ? Colors.white
                                        : Colors.black,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        Text(logToShow[index].content),
                        Text(
                          logToShow[index].time.toString().replaceAll(
                            RegExp(r"\.\w+"),
                            "",
                          ),
                          style: ts.secondary(context),
                        ),
                        TextButton(
                          onPressed: () {
                            Clipboard.setData(
                              ClipboardData(text: logToShow[index].content),
                            );
                          },
                          child: Text("Copy".tl),
                        ),
                        const Divider(),
                      ],
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }

  void saveLog(String log) async {
    saveFile(data: utf8.encode(log), filename: 'log.txt');
  }
}

Future<void> showWebdavSettings(BuildContext context) =>
    showPopUpWidget<void>(context, const _WebdavSetting());

class WebdavSettingsPage extends StatelessWidget {
  const WebdavSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: Appbar(title: Text('WebDAV Sync'.tl)),
      body: _WebdavSettingsBody(onDone: () => closeSettingsSubpage(context)),
    );
  }
}

class _WebdavSetting extends StatelessWidget {
  const _WebdavSetting();

  @override
  Widget build(BuildContext context) {
    return PopUpWidgetScaffold(
      title: 'WebDAV Sync'.tl,
      body: _WebdavSettingsBody(onDone: App.rootPop),
    );
  }
}

class _WebdavSettingsBody extends StatefulWidget {
  const _WebdavSettingsBody({required this.onDone});

  final VoidCallback onDone;

  @override
  State<_WebdavSettingsBody> createState() => _WebdavSettingsBodyState();
}

class _WebdavSettingsBodyState extends State<_WebdavSettingsBody>
    with _UnsavedSettingsGuard<_WebdavSettingsBody> {
  String url = "";
  String user = "";
  String pass = "";
  String disableSync = "";

  bool autoSync = true;

  bool isTesting = false;
  bool upload = true;

  late final TextEditingController _urlController;
  late final TextEditingController _userController;
  late final TextEditingController _passController;
  late final TextEditingController _disableSyncController;

  @override
  void initState() {
    super.initState();
    if (appdata.settings['webdav'] is! List) {
      appdata.settings['webdav'] = [];
    }
    final rawDisableSync = appdata.settings['disableSyncFields'];
    if (rawDisableSync is String && rawDisableSync.trim().isNotEmpty) {
      disableSync = rawDisableSync;
    }
    var configs = appdata.settings['webdav'] as List;
    if (configs.length == 3 && configs.every((value) => value is String)) {
      url = configs[0];
      user = configs[1];
      pass = configs[2];
      autoSync = appdata.implicitData['webdavAutoSync'] ?? true;
    }
    _urlController = TextEditingController(text: url);
    _userController = TextEditingController(text: user);
    _passController = TextEditingController(text: pass);
    _disableSyncController = TextEditingController(text: disableSync);
  }

  @override
  void dispose() {
    _urlController.dispose();
    _userController.dispose();
    _passController.dispose();
    _disableSyncController.dispose();
    super.dispose();
  }

  void onAutoSyncChanged(bool value) {
    setState(() {
      autoSync = value;
      _dirty = true;
    });
  }

  _WebdavQrConfig get currentConfig => _WebdavQrConfig.fromFields(
    url: url,
    user: user,
    pass: pass,
    disableSync: disableSync,
    autoSync: autoSync,
  );

  void showQrCode() {
    var config = currentConfig;
    if (!config.isValid) {
      context.showMessage(message: "WebDAV is not configured.".tl);
      return;
    }
    _showWebdavConfigQrCodeDialog(context, config);
  }

  Future<void> scanQrCode() async {
    if (!App.isAndroid) {
      context.showMessage(
        message: "QR scanning is not supported on this platform.".tl,
      );
      return;
    }
    var config = await context.to<_WebdavQrConfig>(
      () => const _WebdavQrScannerPage(),
    );
    if (!mounted || config == null) {
      return;
    }
    setState(() {
      url = config.url;
      user = config.user;
      pass = config.pass;
      disableSync = config.disableSync;
      autoSync = config.autoSync;
      _dirty = true;
      _urlController.text = url;
      _userController.text = user;
      _passController.text = pass;
      _disableSyncController.text = disableSync;
    });
    context.showMessage(message: "WebDAV configuration imported.".tl);
  }

  @override
  Widget build(BuildContext context) {
    final body = SmoothScrollProvider(
      builder: (context, controller, physics) => SingleChildScrollView(
        controller: controller,
        physics: physics,
        child: SettingsContentLimit(
          child: Column(
            children: [
              const SizedBox(height: 12),
              TextField(
                decoration: InputDecoration(
                  labelText: "URL",
                  hintText: "A valid WebDav directory URL".tl,
                  border: OutlineInputBorder(),
                ),
                controller: _urlController,
                onChanged: (value) {
                  url = value;
                  _dirty = true;
                },
              ),
              const SizedBox(height: 12),
              TextField(
                decoration: InputDecoration(
                  labelText: "Username".tl,
                  border: const OutlineInputBorder(),
                ),
                controller: _userController,
                onChanged: (value) {
                  user = value;
                  _dirty = true;
                },
              ),
              const SizedBox(height: 12),
              TextField(
                decoration: InputDecoration(
                  labelText: "Password".tl,
                  border: const OutlineInputBorder(),
                ),
                controller: _passController,
                onChanged: (value) {
                  pass = value;
                  _dirty = true;
                },
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.qr_code_2),
                      label: Text("Config QR code".tl),
                      onPressed: showQrCode,
                    ),
                  ),
                  if (App.isAndroid) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.qr_code_scanner),
                        label: Text("Scan config".tl),
                        onPressed: scanQrCode,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                decoration: InputDecoration(
                  labelText: "Skip Setting Fields (Optional)".tl,
                  hintText: "field0, field1, field2, ...",
                  hintStyle: TextStyle(color: Theme.of(context).hintColor),
                  border: OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: Icon(Icons.help_outline),
                    onPressed: () {
                      showAppDialog(
                        context: context,
                        builder: (_) => AlertDialog(
                          title: Text("Skip Setting Fields".tl),
                          content: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                "When sync data, skip certain setting fields, which means these won't be uploaded / override."
                                    .tl,
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      "See source code for available fields."
                                          .tl,
                                    ),
                                  ),
                                  Align(
                                    alignment: Alignment.centerRight,
                                    child: IconButton(
                                      icon: const Icon(Icons.open_in_new),
                                      onPressed: () {
                                        launchUrlString(
                                          "https://github.com/Arteiimis/venera-lean/blob/master/lib/foundation/appdata.dart",
                                        );
                                      },
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                controller: _disableSyncController,
                onChanged: (value) {
                  disableSync = value;
                  _dirty = true;
                },
              ),
              const SizedBox(height: 12),
              ListTile(
                leading: Icon(Icons.sync),
                title: Text("Auto Sync Data".tl),
                contentPadding: EdgeInsets.zero,
                trailing: Switch(value: autoSync, onChanged: onAutoSyncChanged),
              ),
              const SizedBox(height: 12),
              RadioGroup<bool>(
                groupValue: upload,
                onChanged: (value) {
                  setState(() {
                    upload = value ?? upload;
                  });
                },
                child: Row(
                  children: [
                    Text("Operation".tl),
                    Radio<bool>(value: true),
                    Text("Upload".tl),
                    Radio<bool>(value: false),
                    Text("Download".tl),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              AnimatedSize(
                duration: AppMotion.standard(context),
                curve: AppMotion.standardCurve,
                child: autoSync
                    ? Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.info_outline, size: 20),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                "Once the operation is successful, app will automatically sync data with the server."
                                    .tl,
                              ),
                            ),
                          ],
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
              const SizedBox(height: 16),
              Center(
                child: Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.save_outlined),
                      label: Text('Save'.tl),
                      onPressed: isTesting
                          ? null
                          : () async {
                              appdata.settings['webdav'] =
                                  url.trim().isEmpty &&
                                      user.trim().isEmpty &&
                                      pass.trim().isEmpty
                                  ? []
                                  : [url.trim(), user, pass];
                              appdata.settings['disableSyncFields'] =
                                  disableSync;
                              appdata.implicitData['webdavAutoSync'] = autoSync;
                              appdata.writeImplicitData();
                              await appdata.saveData(false);
                              if (!context.mounted) return;
                              _dirty = false;
                              context.showMessage(message: 'Saved'.tl);
                              widget.onDone();
                            },
                    ),
                    Button.filled(
                      isLoading: isTesting,
                      onPressed: () async {
                        var oldConfig = appdata.settings['webdav'];
                        var oldAutoSync =
                            appdata.implicitData['webdavAutoSync'];
                        var oldDisableSync =
                            appdata.settings['disableSyncFields'];
                        final sync = DataSync();

                        if (url.trim().isEmpty &&
                            user.trim().isEmpty &&
                            pass.trim().isEmpty) {
                          appdata.settings['webdav'] = [];
                          appdata.implicitData['webdavAutoSync'] = false;
                          appdata.writeImplicitData();
                          appdata.saveData(false);
                          _dirty = false;
                          context.showMessage(message: "Saved".tl);
                          widget.onDone();
                          return;
                        }

                        appdata.settings['webdav'] = [url.trim(), user, pass];
                        appdata.settings['disableSyncFields'] = disableSync;
                        appdata.implicitData['webdavAutoSync'] = autoSync;
                        appdata.writeImplicitData();

                        setState(() {
                          isTesting = true;
                        });
                        var testResult = upload
                            ? await sync.uploadData(force: true)
                            : await sync.downloadData();
                        if (!mounted) return;
                        if (testResult.error) {
                          setState(() {
                            isTesting = false;
                          });
                          appdata.settings['webdav'] = oldConfig;
                          appdata.settings['disableSyncFields'] =
                              oldDisableSync;
                          appdata.implicitData['webdavAutoSync'] = oldAutoSync;
                          appdata.writeImplicitData();
                          appdata.saveData(false);
                          context.showMessage(
                            message: testResult.errorMessage!,
                          );
                          context.showMessage(message: "Saved Failed".tl);
                        } else {
                          appdata.saveData(false);
                          _dirty = false;
                          context.showMessage(message: "Saved".tl);
                          widget.onDone();
                        }
                      },
                      child: Text("Continue".tl),
                    ),
                  ],
                ),
              ),
            ],
          ).paddingHorizontal(16),
        ),
      ),
    );
    return guardUnsavedPage(body, onLeave: App.rootPop);
  }
}
