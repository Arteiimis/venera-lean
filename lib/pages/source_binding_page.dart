import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/app_style.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_source/source_library.dart';
import 'package:venera/network/app_dio.dart';
import 'package:venera/utils/translations.dart';

class SourceBindingPage extends StatefulWidget {
  const SourceBindingPage({super.key});

  @override
  State<SourceBindingPage> createState() => _SourceBindingPageState();
}

class _SourceBindingPageState extends State<SourceBindingPage> {
  String? busyKey;

  Future<void> _bind(ComicSource source) async {
    final libraries = ComicSourceLibraryManager.enabled();
    if (libraries.isEmpty) {
      context.showMessage(message: 'No enabled source libraries'.tl);
      return;
    }
    final library = await showAppDialog<ComicSourceLibrary>(
      context: context,
      builder: (context) => ContentDialog(
        title: 'Select source library'.tl,
        content: Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final library in libraries)
                ListTile(
                  title: Text(library.name),
                  subtitle: Text(library.url),
                  onTap: () => Navigator.pop(context, library),
                ),
            ],
          ),
        ),
      ),
    );
    if (library == null || !mounted) return;
    setState(() => busyKey = source.key);
    try {
      final response = await AppDio().get<String>(
        library.url,
        options: Options(
          responseType: ResponseType.plain,
          headers: {'cache-time': 'no'},
        ),
      );
      if (response.statusCode != 200 || response.data == null) {
        throw const FormatException('Catalog unavailable');
      }
      final raw = jsonDecode(response.data!);
      if (raw is! List) throw const FormatException('Invalid catalog');
      final matches = <({String name, String version, String fileName})>[];
      for (final entry in raw.whereType<Map>()) {
        if (entry['key'] != source.key) continue;
        final url = resolveSourceDownloadUrl(
          url: entry['url']?.toString(),
          fileName: entry['fileName']?.toString(),
          listUrl: library.url,
        );
        if (url == null) continue;
        final segments = Uri.parse(url).pathSegments;
        if (segments.isEmpty || segments.last.isEmpty) continue;
        matches.add((
          name: entry['name']?.toString() ?? source.name,
          version: entry['version']?.toString() ?? '',
          fileName: segments.last,
        ));
      }
      if (!mounted) return;
      if (matches.isEmpty) {
        context.showMessage(message: 'No matching source in this library'.tl);
        return;
      }
      final fileName = await showAppDialog<String>(
        context: context,
        builder: (context) => ContentDialog(
          title: 'Bind source'.tl,
          content: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final entry in matches)
                  ListTile(
                    title: Text(entry.name),
                    subtitle: Text('${entry.version}\n${entry.fileName}'),
                    onTap: () => Navigator.pop(context, entry.fileName),
                  ),
              ],
            ),
          ),
        ),
      );
      if (fileName == null || !mounted) return;
      if (ComicSource.find(source.key) != source ||
          ComicSourceLibraryManager.find(library.id)?.url != library.url) {
        throw StateError('Source or catalog changed');
      }
      await ComicSourceLibraryManager.bindUnassignedSource(
        sourceKey: source.key,
        libraryId: library.id,
        sourceFileName: fileName,
      );
      if (mounted) context.showMessage(message: 'Source bound'.tl);
    } catch (_) {
      if (mounted) {
        context.showMessage(message: 'Failed to bind source. Please retry.'.tl);
      }
    } finally {
      if (mounted) setState(() => busyKey = null);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([appdata.settings, ComicSourceManager()]),
    builder: (context, _) {
      final sources = ComicSource.all()
          .where((s) => ComicSourceLibraryManager.isUnbound(s.key))
          .toList();
      final colors = Theme.of(context).colorScheme;
      return Scaffold(
        appBar: Appbar(title: Text('Manual binding'.tl)),
        body: sources.isEmpty
            ? Center(
                child: Text(
                  'No unbound sources'.tl,
                  style: AppText.bodyMd.copyWith(color: colors.textSecondary),
                ),
              )
            : SmoothScrollProvider(
                builder: (context, controller, physics) => ListView.builder(
                  controller: controller,
                  physics: physics,
                  padding: EdgeInsets.fromLTRB(
                    context.pageGutter,
                    context.pageTopPadding,
                    context.pageGutter,
                    context.pageBottomPadding,
                  ),
                  itemCount: sources.length,
                  itemBuilder: (context, index) {
                    final source = sources[index];
                    return Padding(
                      padding: const EdgeInsets.only(
                        bottom: AppLayout.blockGap,
                      ),
                      child: PaperCard(
                        onTap: busyKey == null ? () => _bind(source) : null,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 56),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        source.name,
                                        style: AppText.labelSm.copyWith(
                                          color: colors.onSurface,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        source.key,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppText.caption.copyWith(
                                          color: colors.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 12),
                                if (busyKey == source.key)
                                  const SizedBox.square(
                                    dimension: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                else
                                  Icon(
                                    Icons.link,
                                    size: 20,
                                    color: colors.textSecondary,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
      );
    },
  );
}
