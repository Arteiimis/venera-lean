part of 'components.dart';

class PageSelector extends StatelessWidget {
  const PageSelector({
    super.key,
    required this.page,
    required this.maxPage,
    required this.onPageChanged,
    this.enabled = true,
  });

  final int page;

  final int? maxPage;

  final ValueChanged<int> onPageChanged;

  final bool enabled;

  Future<void> _jump(BuildContext context) async {
    final current = '$page';
    final target = await showAppDialog<int>(
      context: context,
      builder: (dialogContext) {
        var value = current;
        String? error;
        return StatefulBuilder(
          builder: (context, setState) {
            void submit() {
              final parsed = int.tryParse(value);
              if (parsed == null ||
                  parsed < 1 ||
                  (maxPage != null && parsed > maxPage!)) {
                setState(() => error = "Invalid page".tl);
                return;
              }
              Navigator.of(dialogContext).pop(parsed);
            }

            return ContentDialog(
              title: "Jump to page".tl,
              content: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextFormField(
                  contextMenuBuilder: appTextSelectionContextMenuBuilder,
                  initialValue: current,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  inputFormatters: <TextInputFormatter>[
                    FilteringTextInputFormatter.digitsOnly,
                  ],
                  decoration: InputDecoration(
                    labelText: "Page".tl,
                    errorText: error,
                  ),
                  onChanged: (v) {
                    value = v;
                    if (error != null) setState(() => error = null);
                  },
                  onFieldSubmitted: (_) => submit(),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: Text("Cancel".tl),
                ),
                FilledButton(onPressed: submit, child: Text("Jump".tl)),
              ],
            );
          },
        );
      },
    );
    if (target != null) onPageChanged(target);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final canBack = enabled && page > 1;
    final canNext = enabled && (maxPage == null || page < maxPage!);
    return Row(
      children: [
        FilledButton(
          onPressed: canBack ? () => onPageChanged(page - 1) : null,
          child: Text("Back".tl),
        ).fixWidth(84),
        Expanded(
          child: Center(
            child: Material(
              color: colors.surfaceContainer,
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                key: const ValueKey('page-selector-jump'),
                borderRadius: BorderRadius.circular(8),
                onTap: enabled ? () => _jump(context) : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  child: Text("Page $page / ${maxPage ?? '?'}"),
                ),
              ),
            ),
          ),
        ),
        FilledButton(
          onPressed: canNext ? () => onPageChanged(page + 1) : null,
          child: Text("Next".tl),
        ).fixWidth(84),
      ],
    ).paddingVertical(8).paddingHorizontal(16);
  }
}
