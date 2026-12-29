import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../../core/theme/app_theme.dart';

/// The route is drawn on-device. Loading a street background always requires
/// explicit consent for this view, including when browsing saved activities.
class RouteMap extends StatefulWidget {
  const RouteMap({super.key, required this.points});
  final List<Map<String, dynamic>> points;

  @override
  State<RouteMap> createState() => _RouteMapState();
}

class _RouteMapState extends State<RouteMap> {
  bool _streets = false;

  Future<void> _toggle() async {
    final enable = !_streets &&
        await showDialog<bool>(
              context: context,
              builder: (context) => AlertDialog(
                title: const Text('배경 지도를 불러올까요?'),
                content: const Text('이 화면에서만 OpenStreetMap에 지도를 요청합니다. '
                    '요청한 지도 영역과 IP 주소가 전달되며 데이터가 사용됩니다. '
                    '경로 좌표 목록은 보내지 않아요.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('취소')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('지도 표시')),
                ],
              ),
            ) ==
            true;
    if (mounted) setState(() => _streets = enable);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final track = _project(widget.points);
    if (track.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('이동 경로', style: theme.textTheme.titleSmall),
          TextButton.icon(
            onPressed: _toggle,
            icon: Icon(_streets ? Icons.route : Icons.map_outlined, size: 20),
            label: Text(_streets ? '배경 지도 끄기' : '배경 지도 켜기'),
          ),
        ],
      ),
      ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: ColoredBox(
          color: theme.colorScheme.secondaryContainer,
          child: SizedBox(
            height: 208,
            child: LayoutBuilder(builder: (context, constraints) {
              final size = constraints.biggest;
              Rect bounds = Rect.fromPoints(track.first.xy, track.first.xy);
              for (final p in track) {
                bounds = bounds.expandToInclude(Rect.fromPoints(p.xy, p.xy));
              }
              // Find the closest integer zoom fitting the whole run plus padding.
              int zoom = 17;
              while (zoom > 0 &&
                  (bounds.width * (256 << zoom) > size.width - 40 ||
                      bounds.height * (256 << zoom) > size.height - 40)) {
                zoom--;
              }
              final scale = (256 << zoom).toDouble();
              final origin = bounds.center * scale - size.center(Offset.zero);
              final path = Path();
              for (final p in track) {
                final pixel = p.xy * scale - origin;
                if (p.gap) {
                  path.moveTo(pixel.dx, pixel.dy);
                } else {
                  path.lineTo(pixel.dx, pixel.dy);
                }
              }
              return Stack(
                fit: StackFit.expand,
                children: [
                  if (_streets)
                    for (var x = (origin.dx / 256).floor();
                        x * 256 < origin.dx + size.width;
                        x++)
                      for (var y = (origin.dy / 256).floor();
                          y * 256 < origin.dy + size.height;
                          y++)
                        if (y >= 0 && y < (1 << zoom))
                          Positioned(
                            key: ValueKey((zoom, x, y)),
                            left: x * 256 - origin.dx,
                            top: y * 256 - origin.dy,
                            width: 256,
                            height: 256,
                            child: _MapTile(zoom, x % (1 << zoom), y),
                          ),
                  IgnorePointer(
                    child: CustomPaint(
                      painter: _TrackPainter(
                          path,
                          track.first.xy * scale - origin,
                          track.last.xy * scale - origin,
                          !_streets),
                    ),
                  ),
                ],
              );
            }),
          ),
        ),
      ),
      if (_streets)
        const Text(
            '© OpenStreetMap contributors · ODbL\nwww.openstreetmap.org/copyright',
            textAlign: TextAlign.end,
            style: TextStyle(fontSize: 12)),
    ]);
  }
}

// Normalized Web Mercator. Unwrap longitude so a dateline crossing stays local.
List<({Offset xy, bool gap})> _project(List<Map<String, dynamic>> points) {
  final result = <({Offset xy, bool gap})>[];
  var gap = true;
  for (final point in points) {
    final lat = point['lat'], lng = point['lng'];
    if (lat is! num ||
        lng is! num ||
        !lat.isFinite ||
        !lng.isFinite ||
        lat.abs() > 90 ||
        lng.abs() > 180) {
      gap = true;
      continue;
    }
    var x = (lng + 180) / 360;
    if (result.isNotEmpty) x += (result.last.xy.dx - x).round();
    final radians = lat.clamp(-85.05112878, 85.05112878) * math.pi / 180;
    final y =
        .5 - math.log(math.tan(math.pi / 4 + radians / 2)) / (2 * math.pi);
    result.add((xy: Offset(x, y), gap: gap || point['breakBefore'] == true));
    gap = false;
  }
  return result;
}

class _TrackPainter extends CustomPainter {
  _TrackPainter(this.path, this.start, this.end, this.grid);
  final Path path;
  final Offset start, end;
  final bool grid;

  @override
  void paint(Canvas canvas, Size size) {
    if (grid) {
      final line = Paint()..color = AppTheme.primary.withAlpha(32);
      for (double i = 0; i < size.longestSide; i += 26) {
        canvas.drawLine(Offset(i, 0), Offset(i, size.height), line);
        canvas.drawLine(Offset(0, i), Offset(size.width, i), line);
      }
    }
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 7
      ..color = Colors.white;
    canvas.drawPath(path, paint);
    canvas.drawPath(
        path,
        paint
          ..strokeWidth = 4
          ..color = AppTheme.primary);
    paint.style = PaintingStyle.fill;
    canvas.drawCircle(start, 7, paint..color = Colors.white);
    canvas.drawCircle(start, 5, paint..color = AppTheme.primary);
    canvas.drawCircle(end, 9, paint..color = Colors.white);
    canvas.drawCircle(end, 7, paint..color = AppTheme.copper);
  }

  @override
  bool shouldRepaint(_TrackPainter oldDelegate) => true;
}

class _MapTile extends StatefulWidget {
  const _MapTile(this.z, this.x, this.y);
  final int z, x, y;

  @override
  State<_MapTile> createState() => _MapTileState();
}

class _MapTileState extends State<_MapTile> {
  // The parent keys each tile by (z,x,y), so GPS updates reuse this request.
  late final _bytes = _load();

  Future<Uint8List> _load() async {
    final id = '${widget.z}/${widget.x}/${widget.y}.png';
    final cache = await getTemporaryDirectory();
    final file = File('${cache.path}/osm/${id.replaceAll('/', '-')}');
    final present = await file.exists();
    final headers = <String, String>{
      'User-Agent':
          'GainsAndGuide/1.0 (+https://github.com/mokotan1/gains_and_guide)',
    };
    if (present) {
      final modified = await file.lastModified();
      if (DateTime.now().difference(modified) < const Duration(days: 7)) {
        return file.readAsBytes();
      }
      headers['If-Modified-Since'] = HttpDate.format(modified.toUtc());
    }
    try {
      final response = await http
          .get(Uri.https('tile.openstreetmap.org', '/$id'), headers: headers)
          .timeout(const Duration(seconds: 10));
      if (response.statusCode == 304 && present) {
        await file.setLastModified(DateTime.now());
        return file.readAsBytes();
      }
      if (response.statusCode != 200 ||
          response.headers['content-type'] != 'image/png') {
        throw const HttpException('Map unavailable');
      }
      await file.parent.create(recursive: true);
      await file.writeAsBytes(response.bodyBytes);
      return response.bodyBytes;
    } on Exception {
      if (present) return file.readAsBytes();
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    const fallback = Center(child: Icon(Icons.cloud_off_outlined));
    return FutureBuilder<Uint8List>(
      future: _bytes,
      builder: (context, image) {
        if (image.hasError) return fallback;
        if (!image.hasData) return const SizedBox.shrink();
        return Image.memory(image.requireData,
            fit: BoxFit.fill, errorBuilder: (_, __, ___) => fallback);
      },
    );
  }
}
