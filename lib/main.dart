import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';

import 'app/bootstrap.dart';
import 'app/app_edition.dart';
import 'app/cloudora_app.dart';
import 'features/files/share_intake.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  final gateway = await createTelegramGateway();
  final settingsStore = await createSettingsStore();
  runApp(
    CloudoraApp(
      gateway: gateway,
      settingsStore: settingsStore,
      shareIntake: Platform.isAndroid ? MethodChannelShareIntake() : null,
      chatFactory: AppEdition.current.hasChat
          ? () => createChatGateway(gateway)
          : null,
      filesFactory: () => createFilesServices(gateway),
    ),
  );
}
