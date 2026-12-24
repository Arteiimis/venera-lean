part of 'comic_page.dart';

mixin _ComicPageActions on State<ComicPage> {
  void update();

  ComicDetails get comic;

  ComicSource get comicSource => ComicSource.find(comic.sourceKey)!;

  History? get history;

  bool isLiking = false;

  bool isLiked = false;

  void likeOrUnlike() async {
    if (isLiking) return;
    isLiking = true;
    update();
    var res = await comicSource.likeOrUnlikeComic!(comic.id, isLiked);
    if (res.error) {
      App.rootContext.showMessage(message: res.errorMessage!);
    } else {
      isLiked = !isLiked;
    }
    isLiking = false;
    update();
  }

  bool isAddToLocalFav = false;

  bool isFavorite = false;

  Map<String, String>? _loadedFolders;

  List<String>? _loadedFavorited;

  FavoriteItem _toFavoriteItem() {
    var tags = <String>[];
    for (var e in comic.tags.entries) {
      tags.addAll(e.value.map((tag) => '${e.key}:$tag'));
    }
    return FavoriteItem(
      id: comic.id,
      name: comic.title,
      coverPath: comic.cover,
      author: comic.subTitle ?? comic.uploader ?? '',
      type: comic.comicType,
      tags: tags,
    );
  }

  void openFavPanel() {
    final folders = _loadedFolders;
    final favorited = _loadedFavorited;
    _loadedFolders = null;
    _loadedFavorited = null;
    showSideBar(
      context,
      _FavoritePanel(
        cid: comic.id,
        type: comic.comicType,
        isFavorite: isFavorite,
        onFavorite: (local, network) {
          if (network != null) {
            isFavorite = network;
          }
          if (local != null) {
            isAddToLocalFav = local;
          }
          update();
        },
        favoriteItem: _toFavoriteItem(),
        folders: folders,
        favorited: favorited,
      ),
    );
  }

  void quickFavorite() {
    var folder = appdata.settings['quickFavorite'];
    if (folder is! String) {
      return;
    }
    LocalFavoritesManager().addComic(folder, _toFavoriteItem(), null);
    isAddToLocalFav = true;
    update();
    App.rootContext.showMessage(message: "Added".tl);
  }

  void share() {
    var text = comic.title;
    if (comic.url != null) {
      text += '\n${comic.url}';
    }
    Share.shareText(text);
  }

  void read([int? ep, int? page, int? group]) {
    App.rootContext
        .to(
          () => Reader(
            type: comic.comicType,
            cid: comic.id,
            name: comic.title,
            chapters: comic.chapters,
            initialChapter: ep,
            initialPage: page,
            initialChapterGroup: group,
            history: history ?? History.fromModel(model: comic, ep: 0, page: 0),
            author: comic.findAuthor() ?? '',
            tags: comic.plainTags,
          ),
        )
        .then((_) {
          onReadEnd();
        });
  }

  void continueRead() {
    var ep = history?.ep ?? 1;
    var page = history?.page ?? 1;
    var group = history?.group ?? 1;
    read(ep, page, group);
  }

  void onReadEnd();

  bool hasLocalCopy = false;

  void download({bool replace = false}) async {
    if (LocalManager().isDownloading(comic.id, comic.comicType)) {
      App.rootContext.showMessage(message: "The comic is downloading".tl);
      return;
    }
    if (!replace &&
        comic.chapters == null &&
        LocalManager().isDownloaded(comic.id, comic.comicType, 0)) {
      App.rootContext.showMessage(message: "The comic is downloaded".tl);
      return;
    }
    final jxlSupported = JxlTranscodeService.supported;
    var convertToJxl = jxlSupported && JxlTranscodeService.autoEnabled;
    if (comicSource.archiveDownloader != null) {
      bool useNormalDownload = false;
      List<ArchiveInfo>? archives;
      int selected = -1;
      bool isLoading = false;
      bool isGettingLink = false;
      await showAppDialog(
        context: App.rootContext,
        builder: (context) {
          return StatefulBuilder(
            builder: (context, setState) {
              return ContentDialog(
                title: (replace ? "Re-download" : "Download").tl,
                content: RadioGroup<int>(
                  groupValue: selected,
                  onChanged: (v) {
                    setState(() {
                      selected = v ?? selected;
                    });
                  },
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      RadioListTile<int>(value: -1, title: Text("Normal".tl)),
                      ExpansionTile(
                        expansionAnimationStyle: AppMotion.standardStyleFor(
                          context,
                        ),
                        title: Text("Archive".tl),
                        shape: const RoundedRectangleBorder(
                          borderRadius: BorderRadius.zero,
                        ),
                        collapsedShape: const RoundedRectangleBorder(
                          borderRadius: BorderRadius.zero,
                        ),
                        onExpansionChanged: (b) {
                          if (!isLoading && b && archives == null) {
                            isLoading = true;
                            comicSource.archiveDownloader!
                                .getArchives(comic.id)
                                .then((value) {
                                  if (value.success) {
                                    archives = value.data;
                                  } else {
                                    App.rootContext.showMessage(
                                      message: value.errorMessage!,
                                    );
                                  }
                                  setState(() {
                                    isLoading = false;
                                  });
                                });
                          }
                        },
                        children: [
                          if (archives == null)
                            const ListLoadingIndicator().toCenter()
                          else
                            for (int i = 0; i < archives!.length; i++)
                              RadioListTile<int>(
                                value: i,
                                title: Text(archives![i].title),
                                subtitle: Text(archives![i].description),
                              ),
                        ],
                      ),
                      if (jxlSupported)
                        SwitchListTile(
                          title: Text("Convert to JPEG XL".tl),
                          subtitle: Text(
                            "Slightly lossy; originals are deleted.".tl,
                          ),
                          value: convertToJxl,
                          onChanged: (v) {
                            setState(() {
                              convertToJxl = v;
                            });
                          },
                        ),
                    ],
                  ),
                ),
                actions: [
                  Button.filled(
                    isLoading: isGettingLink,
                    onPressed: () async {
                      if (selected == -1) {
                        useNormalDownload = true;
                        context.pop();
                        return;
                      }
                      setState(() {
                        isGettingLink = true;
                      });
                      var res = await comicSource.archiveDownloader!
                          .getDownloadUrl(comic.id, archives![selected].id);
                      if (res.error) {
                        App.rootContext.showMessage(message: res.errorMessage!);
                        setState(() {
                          isGettingLink = false;
                        });
                      } else if (context.mounted) {
                        if (res.data.isNotEmpty) {
                          LocalManager().addTask(
                            ArchiveDownloadTask(
                              res.data,
                              comic,
                              replace: replace,
                              convertToJxl: jxlSupported ? convertToJxl : null,
                            ),
                          );
                          App.rootContext.showMessage(
                            message:
                                (replace
                                        ? "Re-download started"
                                        : "Download started")
                                    .tl,
                          );
                        }
                        context.pop();
                      }
                    },
                    child: Text("Confirm".tl),
                  ),
                ],
              );
            },
          );
        },
      );
      if (!useNormalDownload) {
        return;
      }
    }

    if (comic.chapters == null) {
      LocalManager().addTask(
        ImagesDownloadTask(
          source: comicSource,
          comicId: comic.id,
          comic: comic,
          replace: replace,
          convertToJxl: jxlSupported ? convertToJxl : null,
        ),
      );
    } else {
      List<int>? selected;
      var downloaded = <int>[];
      final visible = ChapterVisibility.flat(
        comic.chapters!,
        hideDuplicates:
            appdata.settings.getReaderSetting(
              comic.id,
              comic.sourceKey,
              'hideDuplicateChapters',
            ) ==
            true,
      );
      var localComic = LocalManager().find(comic.id, comic.comicType);
      if (localComic != null) {
        for (final rawIndex in visible) {
          if (localComic.downloadedChapters.contains(
            comic.chapters!.ids.elementAt(rawIndex),
          )) {
            downloaded.add(visible.indexOf(rawIndex));
          }
        }
      }
      await showSideBar(
        context,
        _SelectDownloadChapter(
          visible.map((i) => comic.chapters!.titles.elementAt(i)).toList(),
          (v, convert) {
            selected = v.map((i) => visible[i]).toList();
            convertToJxl = convert;
          },
          downloaded,
          replace: replace,
          initialConvertToJxl: convertToJxl,
        ),
      );
      if (selected == null) return;
      LocalManager().addTask(
        ImagesDownloadTask(
          source: comicSource,
          comicId: comic.id,
          comic: comic,
          chapters: selected!.map((i) {
            return comic.chapters!.ids.elementAt(i);
          }).toList(),
          replace: replace,
          convertToJxl: jxlSupported ? convertToJxl : null,
        ),
      );
    }
    App.rootContext.showMessage(
      message: (replace ? "Re-download started" : "Download started").tl,
    );
    update();
  }

  void onTapTag(String tag, String namespace) {
    final target = isAuthorNamespace(namespace)
        ? authorTagTarget(comicSource, namespace, tag)
        : comicSource.handleClickTagEvent?.call(namespace, tag);
    final context = App.mainNavigatorKey?.currentContext ?? App.rootContext;
    target?.jump(context);
  }

  void showMoreActions() {
    var context = App.rootContext;
    showMenuX(context, Offset(context.width - 16, context.padding.top), [
      MenuEntry(
        icon: ReadLaterManager().contains(comic.id, comic.comicType)
            ? Icons.bookmark_remove_outlined
            : Icons.watch_later_outlined,
        text:
            (ReadLaterManager().contains(comic.id, comic.comicType)
                    ? 'Remove from read later'
                    : 'Read later')
                .tl,
        onClick: () {
          final added = !ReadLaterManager().contains(comic.id, comic.comicType);
          final snapshot = Comic(
            comic.title,
            comic.cover,
            comic.id,
            comic.subTitle,
            comic.plainTags,
            comic.description ?? '',
            comic.sourceKey,
            comic.maxPage,
            null,
          );
          if (added) {
            ReadLaterManager().add(snapshot);
          } else {
            ReadLaterManager().remove(comic.id, comic.comicType);
          }
          context.showMessage(
            message:
                (added ? 'Added to read later' : 'Removed from read later').tl,
          );
        },
      ),
      MenuEntry(
        icon: Icons.copy,
        text: "Copy Title".tl,
        onClick: () {
          Clipboard.setData(ClipboardData(text: comic.title));
          context.showMessage(message: "Copied".tl);
        },
      ),
      MenuEntry(
        icon: Icons.copy_rounded,
        text: "Copy ID".tl,
        onClick: () {
          Clipboard.setData(ClipboardData(text: comic.id));
          context.showMessage(message: "Copied".tl);
        },
      ),
      if (comic.url != null)
        MenuEntry(
          icon: Icons.link,
          text: "Copy URL".tl,
          onClick: () {
            Clipboard.setData(ClipboardData(text: comic.url!));
            context.showMessage(message: "Copied".tl);
          },
        ),
      if (comic.url != null)
        MenuEntry(
          icon: Icons.open_in_browser,
          text: "Open in Browser".tl,
          onClick: () {
            launchUrlString(comic.url!);
          },
        ),
    ]);
  }

  void showComments() {
    showSideBar(context, CommentsPage(data: comic, source: comicSource));
  }

  void starRating() {
    if (!comicSource.isLogged) {
      return;
    }
    var rating = 0.0;
    var isLoading = false;
    showAppDialog(
      context: App.rootContext,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) => SimpleDialog(
          title: const Text("Rating"),
          alignment: Alignment.center,
          children: [
            SizedBox(
              height: 100,
              child: Center(
                child: SizedBox(
                  width: 210,
                  child: Column(
                    children: [
                      const SizedBox(height: 10),
                      RatingWidget(
                        padding: 2,
                        onRatingUpdate: (value) => rating = value,
                        value: 1,
                        selectable: true,
                        size: 40,
                      ),
                      const Spacer(),
                      Button.filled(
                        isLoading: isLoading,
                        onPressed: () {
                          setState(() {
                            isLoading = true;
                          });
                          comicSource.starRatingFunc!(comic.id, rating.round())
                              .then((value) {
                                if (value.success) {
                                  App.rootContext.showMessage(
                                    message: "Success".tl,
                                  );
                                  Navigator.of(dialogContext).pop();
                                } else {
                                  App.rootContext.showMessage(
                                    message: value.errorMessage!,
                                  );
                                  setState(() {
                                    isLoading = false;
                                  });
                                }
                              });
                        },
                        child: Text("Submit".tl),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
