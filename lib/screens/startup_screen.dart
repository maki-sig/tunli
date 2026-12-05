import 'package:material_ui/material_ui.dart';

class StartupScreen extends StatefulWidget {
  const StartupScreen({super.key, required this.initialize});

  final Future<Widget> Function() initialize;

  @override
  State<StartupScreen> createState() => _StartupScreenState();
}

class _StartupScreenState extends State<StartupScreen> {
  late final Future<Widget> _app;

  @override
  void initState() {
    super.initState();
    _app = _initializeAfterFirstFrame();
  }

  Future<Widget> _initializeAfterFirstFrame() async {
    final initialize = widget.initialize;
    await WidgetsBinding.instance.endOfFrame;
    try {
      return await initialize();
    } catch (error, stackTrace) {
      debugPrint('Could not start Tunli: $error');
      debugPrintStack(stackTrace: stackTrace);
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Widget>(
      future: _app,
      builder: (context, snapshot) {
        if (snapshot.hasData) return snapshot.requireData;

        return MaterialApp(
          title: 'Tunli',
          debugShowCheckedModeBanner: false,
          themeMode: ThemeMode.light,
          home: Scaffold(
            backgroundColor: Colors.white,
            body: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Image.asset(
                        'assets/tunli_logo.png',
                        width: 112,
                        height: 112,
                        fit: BoxFit.contain,
                        excludeFromSemantics: true,
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Tunli',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w600,
                          color: Colors.black,
                        ),
                      ),
                      if (snapshot.hasError) ...[
                        const SizedBox(height: 16),
                        Semantics(
                          liveRegion: true,
                          child: const Text(
                            'Tunli couldn’t start. Close and reopen the app.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.black),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
