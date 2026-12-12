import 'package:kover/generated/l10n/app_localizations.dart';
import 'package:kover/utils/constants/layout_constants.dart';
import 'package:material_ui/material_ui.dart';

class DownloadsClearedPopup extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return AlertDialog(
      scrollable: true,
      title: Text(l.downloadsClearedDialogTitle),
      content: Column(
        spacing: LayoutConstants.mediumPadding,
        mainAxisSize: .min,
        crossAxisAlignment: .start,
        children: [
          Text(l.downloadsClearedDescription),
          Text(l.downloadsClearedNote),
        ],
      ),
      actions: [
        FilledButton(
          onPressed: () {
            Navigator.of(context).pop();
          },
          child: Text(l.gotIt),
        ),
      ],
    );
  }
}
