/// The route, endpoint markers and attribution button drawn by `RunMap`.
library;

import 'package:design_system/design_system.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workout_app/models/run_track.dart';

/// [points] as map coordinates.
List<LatLng> toLatLngs(List<RunPoint> points) => [
  for (final p in points) LatLng(p.latitude, p.longitude),
];

/// The route as one polyline; drawn even when no tile ever loads.
PolylineLayer routeLayer(List<LatLng> coords, ColorScheme scheme) =>
    PolylineLayer(
      polylines: [
        Polyline(
          points: coords,
          strokeWidth: 5,
          color: scheme.primary,
          borderStrokeWidth: 2,
          borderColor: scheme.surface,
        ),
      ],
    );

Marker _dot(LatLng at, Color fill, Color ink, IconData icon) => Marker(
  point: at,
  child: CircleAvatar(
    backgroundColor: fill,
    foregroundColor: ink,
    child: Icon(icon, size: AppTextSize.body),
  ),
);

/// The user's own position before any run point exists: the accent dot.
MarkerLayer positionLayer(LatLng at, ColorScheme scheme) => MarkerLayer(
  markers: [_dot(at, scheme.primary, scheme.onPrimary, Icons.navigation)],
);

/// Start marker (green play), and either the live position (accent dot) or
/// the finish flag (red); no end marker for a one-point track.
MarkerLayer endpointLayer(
  List<LatLng> coords, {
  required bool live,
  required ColorScheme scheme,
  required AppStatusColors status,
}) {
  final ink = scheme.onPrimary;
  final start = _dot(coords.first, status.success, ink, Icons.play_arrow);
  final last = coords.last;
  return MarkerLayer(
    markers: [
      start,
      if (live)
        _dot(last, scheme.primary, ink, Icons.navigation)
      else if (coords.length > 1)
        _dot(last, scheme.error, ink, Icons.flag),
    ],
  );
}

/// The collapsed, icon-only OSM credit; the (c) text shows only when tapped
/// and goes away again when the map moves.
///
/// Our own, because flutter_map's `RichAttributionWidget` draws its button at
/// half opacity (under 3:1 on a tile) and 24 px high.
class MapCredit extends StatefulWidget {
  /// Creates the credit; a child of [FlutterMap].
  const MapCredit({super.key});

  @override
  State<MapCredit> createState() => _MapCreditState();
}

class _MapCreditState extends State<MapCredit> {
  bool _open = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Reading the camera makes every map move land here.
    MapCamera.of(context);
    _open = false;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Align(
        alignment: Alignment.bottomRight,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_open)
                Flexible(
                  child: ColoredBox(
                    color: scheme.surface,
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        '\u00a9 OpenStreetMap contributors',
                        style: TextStyle(color: scheme.onSurface),
                      ),
                    ),
                  ),
                ),
              // A panel behind the button: it reads on any map.
              AppPanel(
                child: AppTip(
                  word: 'Credits',
                  child: IconButton(
                    onPressed: () => setState(() => _open = !_open),
                    icon: const Icon(
                      Icons.info_outline,
                      semanticLabel: 'Map attribution',
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
