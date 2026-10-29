import 'package:flutter/widgets.dart';

import 'app/bootstrap.dart';
import 'app/cloudora_app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final gateway = await createTelegramGateway();
  runApp(CloudoraApp(gateway: gateway));
}
