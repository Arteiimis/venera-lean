import 'package:material_ui/material_ui.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/utils/translations.dart';

import 'comic_source_page.dart';

Widget buildSourceEmptyState({
  required BuildContext context,
  required String title,
  required VoidCallback onManage,
  bool withAppbar = false,
}) {
  var message = title.tl;
  message += '\n';
  VoidCallback onTap;
  if (ComicSource.isEmpty) {
    message += "Please add some sources".tl;
    onTap = () {
      context.to(() => ComicSourcePage());
    };
  } else {
    message += "Please check your settings".tl;
    onTap = onManage;
  }
  return NetworkError(
    message: message,
    retry: onTap,
    withAppbar: withAppbar,
    buttonText: "Manage".tl,
  );
}
