import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:library_nitc/models/checkout_session.dart';
import 'package:library_nitc/services/checkout_service.dart';
import 'package:library_nitc/theme/app_colors.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';
import 'auth_provider.dart';

/// Scans a kiosk payload, verifies it with the backend, then presents the
/// detected books for selection. Checkout submission is intentionally separate.
class QrScannerPage extends StatefulWidget {
  const QrScannerPage({super.key});
  @override
  State<QrScannerPage> createState() => _QrScannerPageState();
}

class _QrScannerPageState extends State<QrScannerPage> {
  final _controller = MobileScannerController(formats: const [BarcodeFormat.qrCode], detectionSpeed: DetectionSpeed.noDuplicates, cameraResolution: const Size(1280, 720), autoZoom: true);
  final _service = CheckoutService();
  bool _busy = false;
  String? _error;

  @override
  void dispose() { _controller.dispose(); super.dispose(); }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_busy) return;
    final payload = capture.barcodes.map((b) => b.rawValue).whereType<String>().firstOrNull;
    if (payload == null) return;
    setState(() { _busy = true; _error = null; });
    unawaited(_controller.pause());
    try {
      final token = context.read<AuthProvider>().accessToken;
      if (token == null) throw const CheckoutException('Please sign in again to start a checkout.');
      final session = await _service.createSession(payload, token);
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => CheckoutSelectionPage(session: session)));
      if (mounted && !_busy) return;
      if (mounted) setState(() => _busy = false);
      unawaited(_controller.start());
    } on CheckoutException catch (e) {
      if (!mounted) return;
      setState(() { _busy = false; _error = e.message; });
      unawaited(_controller.start());
    } on TimeoutException {
      if (!mounted) return;
      setState(() { _busy = false; _error = 'The request took too long. Check your connection and scan again.'; });
      unawaited(_controller.start());
    } catch (_) {
      if (!mounted) return;
      setState(() { _busy = false; _error = 'Could not verify this code. Check your connection and try again.'; });
      unawaited(_controller.start());
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(backgroundColor: Colors.transparent, foregroundColor: Colors.white, title: const Text('Scan kiosk QR'), centerTitle: true),
    body: Stack(fit: StackFit.expand, children: [
      MobileScanner(controller: _controller, onDetect: _onDetect, useAppLifecycleState: !_busy),
      Center(child: Container(width: 260, height: 260, decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 3), borderRadius: BorderRadius.circular(24)))),
      Align(alignment: Alignment.bottomCenter, child: SafeArea(child: Container(width: double.infinity, margin: const EdgeInsets.all(18), padding: const EdgeInsets.all(18), decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, borderRadius: BorderRadius.circular(20)), child: _busy ? const Row(children: [CircularProgressIndicator(), SizedBox(width: 16), Expanded(child: Text('Verifying kiosk code…'))]) : Column(mainAxisSize: MainAxisSize.min, children: [Text(_error ?? 'Point the camera at the QR code on the kiosk', textAlign: TextAlign.center), const SizedBox(height: 8), TextButton.icon(onPressed: _openSample, icon: const Icon(Icons.preview_outlined), label: const Text('Preview sample selection')), if (_error != null) TextButton.icon(onPressed: () => setState(() => _error = null), icon: const Icon(Icons.qr_code_scanner), label: const Text('Scan again'))]))))
    ]),
  );

  void _openSample() {
    final now = DateTime.now().toUtc();
    final sample = CheckoutSession(
      id: 'sample-preview',
      expiresAt: now.add(const Duration(minutes: 3)),
      capacity: 2,
      books: const [
        CheckoutBook(barcode: 'NITC-0001842', title: 'The Design of Everyday Things', author: 'Don Norman', callNumber: '745.2 NOR'),
        CheckoutBook(barcode: 'NITC-0003197', title: 'Clean Code', author: 'Robert C. Martin', callNumber: '005.1 MAR'),
        CheckoutBook(barcode: 'NITC-0004721', title: 'Introduction to Algorithms', author: 'Thomas H. Cormen et al.', callNumber: '005.1 COR'),
      ],
    );
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => CheckoutSelectionPage(session: sample)));
  }
}

class CheckoutSelectionPage extends StatefulWidget {
  final CheckoutSession session;
  const CheckoutSelectionPage({super.key, required this.session});
  @override
  State<CheckoutSelectionPage> createState() => _CheckoutSelectionPageState();
}

class _CheckoutSelectionPageState extends State<CheckoutSelectionPage> with WidgetsBindingObserver {
  late final Set<int> _selected;
  late final DateTime _startedAt;
  Timer? _timer;
  bool _expired = false;
  DateTime _now = DateTime.now().toUtc();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startedAt = DateTime.now().toUtc();
    _selected = {for (var i = 0; i < widget.session.books.length && i < widget.session.capacity; i++) i};
    _updateExpiry();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _updateExpiry());
  }

  @override
  void dispose() { WidgetsBinding.instance.removeObserver(this); _timer?.cancel(); super.dispose(); }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) { if (state == AppLifecycleState.resumed) _updateExpiry(); }
  void _updateExpiry() {
    _now = DateTime.now().toUtc();
    final expired = !widget.session.expiresAt.isAfter(DateTime.now().toUtc());
    if (!mounted) return;
    final becameExpired = expired && !_expired;
    setState(() => _expired = expired);
    if (becameExpired) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('This checkout session has expired. Scan the kiosk code again.')));
  }
  String _remaining() {
    final seconds = widget.session.expiresAt.difference(_now).inSeconds;
    if (seconds <= 0) return 'Expired';
    final m = seconds ~/ 60; final s = seconds % 60;
    return m > 0 ? '${m}m ${s.toString().padLeft(2, '0')}s' : '${s}s';
  }
  void _toggle(int i) {
    if (_expired) return;
    setState(() {
      if (_selected.contains(i)) { _selected.remove(i); }
      else if (_selected.length < widget.session.capacity) { _selected.add(i); }
    });
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final cs = Theme.of(context).colorScheme;
    final left = session.expiresAt.difference(_now);
    final duration = session.expiresAt.difference(_startedAt).inMilliseconds;
    final progress = duration <= 0 ? 0.0 : (left.inMilliseconds / duration).clamp(0.0, 1.0);
    return Scaffold(
      appBar: AppBar(title: const Text('Self checkout'), centerTitle: true),
      body: SafeArea(child: Column(children: [
        Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(20, 18, 20, 16), children: [
          Container(padding: const EdgeInsets.all(18), decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(20)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [Icon(Icons.menu_book_rounded, color: cs.onPrimaryContainer), const SizedBox(width: 10), Expanded(child: Text('Choose your books', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: cs.onPrimaryContainer)))]),
            const SizedBox(height: 16),
            Row(children: [Expanded(child: _Metric(label: 'SELECTED', value: '${_selected.length}')), Expanded(child: _Metric(label: 'CAPACITY', value: '${session.capacity}')), Expanded(child: _Metric(label: 'TIME LEFT', value: _remaining()))]),
            const SizedBox(height: 14), SizedBox(width: double.infinity, child: LinearProgressIndicator(value: progress, minHeight: 5, borderRadius: BorderRadius.circular(4))),
          ])),
          const SizedBox(height: 20),
          Row(children: [Expanded(child: Text('Detected books', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold))), Text('${session.books.length} found', style: TextStyle(color: cs.onSurfaceVariant))]),
          const SizedBox(height: 6),
          Text(_expired ? 'Session expired. Scan a new kiosk code to continue.' : session.capacity == 0 ? 'No checkout capacity is available for this account.' : 'Select up to ${session.capacity} ${session.capacity == 1 ? 'book' : 'books'}.', style: TextStyle(color: cs.onSurfaceVariant)),
          const SizedBox(height: 12),
          if (session.books.isEmpty) _EmptyBooks(onScanAgain: () => Navigator.of(context).pop()) else ...List.generate(session.books.length, (i) => _BookTile(book: session.books[i], selected: _selected.contains(i), disabled: _expired || (!_selected.contains(i) && _selected.length >= session.capacity), onTap: () => _toggle(i))),
          if (session.books.isNotEmpty && _selected.length >= session.capacity && session.books.length > session.capacity) Padding(padding: const EdgeInsets.only(top: 10), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(Icons.info_outline, size: 18, color: cs.primary), const SizedBox(width: 8), Expanded(child: Text('Selection limit reached. Deselect a book to choose another.', style: TextStyle(color: cs.onSurfaceVariant)))])),
          const SizedBox(height: 8),
          Text('Session ${session.id}', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
        ])),
        Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 16), child: SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: _expired ? () => Navigator.of(context).pop() : null, icon: Icon(_expired ? Icons.qr_code_scanner : Icons.lock_clock_outlined), label: Text(_expired ? 'Scan kiosk QR again' : 'Selection saved')))),
      ])),
    );
  }
}

class _Metric extends StatelessWidget {
  final String label, value;
  const _Metric({required this.label, required this.value});
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, style: TextStyle(fontSize: 10, letterSpacing: 1, fontWeight: FontWeight.w700, color: Theme.of(context).colorScheme.onPrimaryContainer.withValues(alpha: .7))), const SizedBox(height: 3), Text(value, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Theme.of(context).colorScheme.onPrimaryContainer))]);
}

class _BookTile extends StatelessWidget {
  final CheckoutBook book;
  final bool selected, disabled;
  final VoidCallback onTap;
  const _BookTile({required this.book, required this.selected, required this.disabled, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Opacity(opacity: disabled ? .55 : 1, child: Card(color: selected ? cs.primaryContainer : cs.surfaceContainerLow, elevation: 0, margin: const EdgeInsets.only(bottom: 10), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: selected ? cs.primary : cs.outlineVariant, width: selected ? 1.5 : 1)), child: InkWell(onTap: disabled ? null : onTap, borderRadius: BorderRadius.circular(16), child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14), child: Row(children: [Container(width: 42, height: 48, decoration: BoxDecoration(color: selected ? cs.primary.withValues(alpha: .12) : cs.surface, borderRadius: BorderRadius.circular(10)), child: Icon(Icons.menu_book_outlined, color: selected ? cs.primary : cs.onSurfaceVariant)), const SizedBox(width: 13), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(book.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, color: cs.onSurface)), if (book.author != null) Text(book.author!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)), const SizedBox(height: 4), Text('Barcode  ${book.barcode}', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)), if (book.callNumber != null) Text('Call no.  ${book.callNumber}', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant))])), Checkbox(value: selected, onChanged: disabled ? null : (_) => onTap(), activeColor: AppColors.primary)])))));
  }
}

class _EmptyBooks extends StatelessWidget {
  final VoidCallback onScanAgain;
  const _EmptyBooks({required this.onScanAgain});
  @override
  Widget build(BuildContext context) { final cs = Theme.of(context).colorScheme; return Container(margin: const EdgeInsets.only(top: 20), padding: const EdgeInsets.all(24), decoration: BoxDecoration(color: cs.surfaceContainerLow, borderRadius: BorderRadius.circular(20)), child: Column(children: [Icon(Icons.auto_stories_outlined, size: 40, color: cs.onSurfaceVariant), const SizedBox(height: 12), Text('No books detected', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)), const SizedBox(height: 6), Text('Place your books on the kiosk and scan its QR code again.', textAlign: TextAlign.center, style: TextStyle(color: cs.onSurfaceVariant)), const SizedBox(height: 14), OutlinedButton.icon(onPressed: onScanAgain, icon: const Icon(Icons.qr_code_scanner), label: const Text('Scan kiosk QR again'))])); }
}
