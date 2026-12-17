import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

/// Proverbial — Flutter port of LambdaTest's "Proverbial" sample app, used to
/// demo Patrol tests running on LambdaTest (TestMu AI) real devices.
///
/// Every interactive widget has a stable [Key] so Patrol tests can find it
/// with `$(#key)` independent of copy changes.
void main() => runApp(const ProverbialApp());

class ProverbialApp extends StatelessWidget {
  const ProverbialApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Proverbial',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0EBAC5)),
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  static const welcomeText =
      'Hello! Welcome to lambdatest Sample App called Proverbial';
  static const proverbialText = 'Proverbial means example';

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  bool _showProverbial = false;
  int _notificationCount = 0;

  void _toggleText() => setState(() => _showProverbial = !_showProverbial);

  void _showToast() {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          key: Key('toastMessage'),
          content: Text('Toast should be visible'),
          duration: Duration(seconds: 3),
        ),
      );
  }

  void _showNotification() {
    setState(() => _notificationCount++);
    final messenger = ScaffoldMessenger.of(context)..clearMaterialBanners();
    messenger.showMaterialBanner(
      MaterialBanner(
        key: const Key('notificationBanner'),
        content: Text('Test Notification #$_notificationCount'),
        leading: const Icon(Icons.notifications_active),
        actions: [
          TextButton(
            key: const Key('dismissNotification'),
            onPressed: messenger.hideCurrentMaterialBanner,
            child: const Text('DISMISS'),
          ),
        ],
      ),
    );
  }

  void _open(Widget page) {
    ScaffoldMessenger.of(context).clearMaterialBanners();
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Proverbial'),
        backgroundColor: Theme.of(context).colorScheme.primaryContainer,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text(
              _showProverbial
                  ? HomePage.proverbialText
                  : HomePage.welcomeText,
              key: const Key('textbox'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 32),
            _ActionButton(
              key: const Key('Text'),
              label: 'Text',
              icon: Icons.text_fields,
              onPressed: _toggleText,
            ),
            _ActionButton(
              key: const Key('notification'),
              label: 'Notification',
              icon: Icons.notifications,
              onPressed: _showNotification,
            ),
            _ActionButton(
              key: const Key('toast'),
              label: 'Toast',
              icon: Icons.chat_bubble_outline,
              onPressed: _showToast,
            ),
            _ActionButton(
              key: const Key('geoLocation'),
              label: 'Geolocation',
              icon: Icons.location_on,
              onPressed: () => _open(const GeolocationPage()),
            ),
            _ActionButton(
              key: const Key('speedTest'),
              label: 'Speed Test',
              icon: Icons.speed,
              onPressed: () => _open(const SpeedTestPage()),
            ),
            _ActionButton(
              key: const Key('webview'),
              label: 'Browser',
              icon: Icons.public,
              onPressed: () => _open(const BrowserPage()),
            ),
            _ActionButton(
              key: const Key('upload'),
              label: 'Upload Photo',
              icon: Icons.upload_file,
              onPressed: () => _open(const UploadPage()),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: FilledButton.icon(
        onPressed: onPressed,
        icon: Icon(icon),
        label: Text(label),
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
      ),
    );
  }
}

/// Shows device locale/timezone info — a stand-in for Proverbial's
/// geolocation screen that needs no location permission or plugin.
class GeolocationPage extends StatelessWidget {
  const GeolocationPage({super.key});

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context);
    final now = DateTime.now();
    return Scaffold(
      appBar: AppBar(title: const Text('Geolocation')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Locale: $locale', key: const Key('locale')),
            const SizedBox(height: 8),
            Text('Time zone: ${now.timeZoneName}', key: const Key('timezone')),
          ],
        ),
      ),
    );
  }
}

/// Simulated speed test with deterministic result so tests are stable.
class SpeedTestPage extends StatefulWidget {
  const SpeedTestPage({super.key});

  @override
  State<SpeedTestPage> createState() => _SpeedTestPageState();
}

class _SpeedTestPageState extends State<SpeedTestPage> {
  bool _running = false;
  String? _result;

  Future<void> _start() async {
    setState(() {
      _running = true;
      _result = null;
    });
    await Future<void>.delayed(const Duration(seconds: 2));
    if (!mounted) return;
    setState(() {
      _running = false;
      _result = 'Download: 94.2 Mbps';
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Speed Test')),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_running)
              const CircularProgressIndicator(key: Key('speedProgress'))
            else if (_result != null)
              Text(
                _result!,
                key: const Key('speedResult'),
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            const SizedBox(height: 24),
            FilledButton(
              key: const Key('startSpeedTest'),
              onPressed: _running ? null : _start,
              child: const Text('START'),
            ),
          ],
        ),
      ),
    );
  }
}

/// URL entry screen mirroring Proverbial's Browser tab (no WebView plugin).
class BrowserPage extends StatefulWidget {
  const BrowserPage({super.key});

  @override
  State<BrowserPage> createState() => _BrowserPageState();
}

class _BrowserPageState extends State<BrowserPage> {
  final _controller = TextEditingController();
  String? _loaded;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _go() {
    final url = _controller.text.trim();
    setState(() => _loaded = url.isEmpty ? null : url);
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Browser')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('url'),
                    controller: _controller,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      hintText: 'Enter URL',
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => _go(),
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton(
                  key: const Key('find'),
                  onPressed: _go,
                  child: const Text('GO'),
                ),
              ],
            ),
            const SizedBox(height: 24),
            Text(
              _loaded == null ? 'No page loaded' : 'Loaded: $_loaded',
              key: const Key('browserStatus'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Picks a photo through the OS picker (Android Photo Picker / iOS PHPicker).
/// On LambdaTest the photo comes from the `uploadMedia` capability, which
/// pushes uploaded media into the device gallery before the test starts.
class UploadPage extends StatefulWidget {
  const UploadPage({super.key});

  @override
  State<UploadPage> createState() => _UploadPageState();
}

class _UploadPageState extends State<UploadPage> {
  String _status = 'No file selected';

  Future<void> _pick() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (!mounted) return;
    if (file == null) {
      setState(() => _status = 'Picker cancelled');
      return;
    }
    final bytes = await file.length();
    if (!mounted) return;
    setState(() => _status = 'Picked: ${file.name} ($bytes bytes)');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Upload Photo')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            FilledButton.icon(
              key: const Key('pickImage'),
              onPressed: _pick,
              icon: const Icon(Icons.photo_library),
              label: const Text('Choose from gallery'),
            ),
            const SizedBox(height: 24),
            Text(_status, key: const Key('pickedFile')),
          ],
        ),
      ),
    );
  }
}
