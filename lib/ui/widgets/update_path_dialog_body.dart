import 'package:flutter/material.dart';

import 'package:namida/controller/settings_controller.dart';
import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';

class UpdatePathDialogBody extends StatelessWidget {
  final String text;

  const UpdatePathDialogBody({
    super.key,
    required this.text,
  });

  void _togglePreventDuplicates() {
    final setting = settings.preventPlaylistDuplicatesOnPathUpdate;
    setting.save(!setting.value);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.all(12.0),
          child: NamidaText(
            text,
            style: NText.medium,
          ),
        ),
        ListTileWithCheckMark(
          activeRx: settings.preventPlaylistDuplicatesOnPathUpdate,
          icon: Broken.broom,
          title: lang.preventDuplicatesInPlaylists,
          onTap: _togglePreventDuplicates,
        ),
      ],
    );
  }
}
