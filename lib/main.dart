import 'package:material_ui/material_ui.dart';

import 'data/session.dart';
import 'ui/home.dart';
import 'ui/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(ViewerApp(await LibraryState.load()));
}

class ViewerApp extends StatelessWidget {
  const ViewerApp(this.library, {super.key});
  final LibraryState library;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: library,
    builder: (_, _) => LibraryScope(
      library: library,
      child: MaterialApp(
        key: ObjectKey(library.api),
        title: 'Han1meViewer',
        debugShowCheckedModeBanner: false,
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: viewerTheme(Brightness.light, library.themeColor),
        darkTheme: viewerTheme(Brightness.dark, library.themeColor),
        themeMode: ThemeMode.values.byName(library.theme),
        home: HomePage(library),
      ),
    ),
  );
}
