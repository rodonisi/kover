import 'package:material_ui/material_ui.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:kover/generated/l10n/app_localizations.dart';
import 'package:kover/utils/constants/kover_icons.dart';
import 'package:kover/utils/constants/layout_constants.dart';
import 'package:kover/widgets/util/sliver_bottom_padding.dart';

class CustomHeadersSheet extends HookWidget {
  final Map<String, String> initialHeaders;
  final ValueChanged<Map<String, String>> onChanged;

  const new({
    super.key,
    required this.initialHeaders,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final headers = useState(Map<String, String>.from(initialHeaders));

    void setHeaders(Map<String, String> value) {
      headers.value = value;
      onChanged(value);
    }

    void addHeader(String key, String value) {
      final trimmedKey = key.trim();
      final trimmedValue = value.trim();
      if (trimmedKey.isEmpty || trimmedValue.isEmpty) return;

      setHeaders({...headers.value, trimmedKey: trimmedValue});
    }

    void removeHeader(String key) {
      final updated = Map<String, String>.from(headers.value)..remove(key);
      setHeaders(updated);
    }

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: _AddHeaderForm(onAdd: addHeader),
        ),
        const SliverToBoxAdapter(
          child: SizedBox(height: LayoutConstants.largePadding),
        ),
        if (headers.value.isNotEmpty) ...[
          SliverPadding(
            padding: const EdgeInsets.symmetric(
              horizontal: LayoutConstants.mediumPadding,
              vertical: LayoutConstants.smallPadding,
            ),
            sliver: SliverToBoxAdapter(
              child: Row(
                mainAxisAlignment: .spaceBetween,
                children: [
                  Text(
                    l.savedHeaders,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  TextButton.icon(
                    label: Text(l.clearAll),
                    icon: const Icon(KoverIcons.trash),
                    style: TextButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.error,
                    ),
                    onPressed: () => setHeaders({}),
                  ),
                ],
              ),
            ),
          ),
          SliverList.separated(
            itemCount: headers.value.length,
            itemBuilder: (context, index) {
              final entry = headers.value.entries.elementAt(index);
              return _HeaderListEntry(
                entry: entry,
                onRemove: () => removeHeader(entry.key),
              );
            },
            separatorBuilder: (context, index) =>
                const SizedBox(height: LayoutConstants.mediumPadding),
          ),
        ],
        const SliverBottomPadding(),
      ],
    );
  }
}

class _HeaderListEntry extends StatelessWidget {
  final MapEntry<String, String> entry;
  final VoidCallback onRemove;

  const new({
    required this.entry,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return Card.filled(
      margin: const EdgeInsets.symmetric(
        horizontal: LayoutConstants.mediumPadding,
      ),
      child: ListTile(
        title: Text(entry.key),
        subtitle: Text(entry.value),
        trailing: IconButton(
          icon: Icon(
            KoverIcons.trash,
            color: Theme.of(context).colorScheme.error,
          ),
          onPressed: onRemove,
        ),
      ),
    );
  }
}

class _AddHeaderForm extends HookWidget {
  final void Function(String key, String value) onAdd;

  const new({required this.onAdd});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final keyController = useTextEditingController();
    final valueController = useTextEditingController();
    useListenable(keyController);
    useListenable(valueController);

    final canAdd =
        keyController.text.isNotEmpty && valueController.text.isNotEmpty;

    return Card.filled(
      margin: const EdgeInsets.symmetric(
        horizontal: LayoutConstants.mediumPadding,
      ),
      child: Padding(
        padding: const EdgeInsets.all(LayoutConstants.mediumPadding),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .start,
          spacing: LayoutConstants.mediumPadding,
          children: [
            TextField(
              controller: keyController,
              decoration: InputDecoration(labelText: l.headerName),
            ),
            TextField(
              controller: valueController,
              decoration: InputDecoration(labelText: l.headerValue),
            ),
            Row(
              mainAxisAlignment: .end,
              children: [
                FilledButton.icon(
                  label: Text(l.addHeader),
                  icon: const Icon(KoverIcons.add),
                  onPressed: canAdd
                      ? () {
                          onAdd(keyController.text, valueController.text);
                          keyController.clear();
                          valueController.clear();
                        }
                      : null,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
