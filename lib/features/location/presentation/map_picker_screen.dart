import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/survey.dart';
import '../../../core/ui/controls.dart';
import '../../../core/ui/elements.dart';
import '../../../core/utils/distance_utils.dart';
import '../../../core/utils/result.dart';
import '../../../providers/app_providers.dart';
import '../../settings/presentation/settings_button.dart';
import '../application/location_providers.dart';
import '../data/place_search_service.dart';
import '../domain/geo_point.dart';
import 'location_disclosure.dart';
import '../../../core/utils/time_format.dart';

/// Arguments passed to the picker via `context.push(..., extra: ...)`.
class MapPickerArgs {
  const MapPickerArgs({this.point, this.radiusMetres});

  final GeoPoint? point;
  final double? radiusMetres;
}

/// Google Maps picker, styled to the Survey palette, with the alarm radius
/// drawn around the selected pin.
class MapPickerScreen extends ConsumerStatefulWidget {
  const MapPickerScreen({this.initial, super.key});

  final MapPickerArgs? initial;

  @override
  ConsumerState<MapPickerScreen> createState() => _MapPickerScreenState();
}

class _MapPickerScreenState extends ConsumerState<MapPickerScreen> {
  /// Geographic centre of India: the previous default view, kept as is.
  static const LatLng _defaultCenter = LatLng(20.5937, 78.9629);

  /// Below this zoom the camera is "country level" and biasing search
  /// results toward its centre would be misleading.
  static const double _minZoomForSearchBias = 9;

  final TextEditingController _search = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  GoogleMapController? _map;
  GeoPoint? _selected;
  String _query = '';
  bool _searching = false;

  // Search-as-you-type.
  Timer? _debounce;
  int _suggestSeq = 0;
  List<PlaceSuggestion> _suggestions = const <PlaceSuggestion>[];
  bool _suggesting = false;

  /// One Places session per search; renewed after a place is picked.
  String _session = const Uuid().v4();
  bool _locating = false;
  bool _hasLocationPermission = false;
  CameraPosition? _camera;

  @override
  void initState() {
    super.initState();
    _selected = widget.initial?.point;
    _refreshLocationPermission();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    // The GoogleMap widget disposes its own controller.
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  double get _radius =>
      widget.initial?.radiusMetres ?? AppConstants.defaultTriggerDistance;

  LatLng? get _selectedLatLng => _selected == null
      ? null
      : LatLng(_selected!.latitude, _selected!.longitude);

  Future<void> _refreshLocationPermission() async {
    final bool granted =
        await ref.read(locationServiceProvider).hasPermission();
    if (!mounted) return;
    setState(() => _hasLocationPermission = granted);
  }

  /// The raw state: "denied forever" needs its own message.
  Future<LocationPermission> _safeCheckPermission() async {
    try {
      return await Geolocator.checkPermission();
    } catch (_) {
      return LocationPermission.denied;
    }
  }

  Future<void> _goToCurrentLocation() async {
    if (_locating) return;
    setState(() => _locating = true);
    try {
      LocationPermission permission = await _safeCheckPermission();
      if (permission == LocationPermission.denied) {
        if (!mounted || !await ensureLocationDisclosure(context, ref)) return;
        try {
          permission = await Geolocator.requestPermission();
        } catch (_) {}
      }
      await _refreshLocationPermission();
      if (permission == LocationPermission.deniedForever) {
        _toast('Location permission is blocked. Enable it in Settings.');
        return;
      }

      // Location switched off: offer Google's in-place switch first.
      if (!await ref.read(locationServiceProvider).isServiceEnabled()) {
        final bool on =
            await ref.read(permissionServiceProvider).enableLocationService();
        if (!on) {
          _toast('Location is off. Turn it on to find where you are.');
          return;
        }
      }

      final GeoPoint? here =
          await currentGeoPoint(ref.read(locationServiceProvider));
      if (here == null) {
        _toast('Could not get your current location.');
        return;
      }
      _select(here, fromSearch: false);
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  GeoPoint? get _searchBias {
    final CameraPosition? camera = _camera;
    return camera != null && camera.zoom >= _minZoomForSearchBias
        ? GeoPoint(
            latitude: camera.target.latitude,
            longitude: camera.target.longitude,
          )
        : null;
  }

  /// Waits for a pause in typing ([AppConstants.suggestDebounce]), then asks
  /// for suggestions. Responses that arrive after the text moved on are
  /// dropped, so the list never shows results for an older query.
  void _onQueryChanged(String text) {
    _debounce?.cancel();
    final String query = text.trim();
    if (query.length < AppConstants.suggestMinChars &&
        PlaceSearchService.parseCoordinates(query) == null) {
      _suggestSeq++;
      if (_suggestions.isNotEmpty || _suggesting) {
        setState(() {
          _suggestions = const <PlaceSuggestion>[];
          _suggesting = false;
        });
      }
      return;
    }
    _debounce =
        Timer(AppConstants.suggestDebounce, () => _fetchSuggestions(query));
  }

  Future<void> _fetchSuggestions(String query) async {
    final int seq = ++_suggestSeq;
    setState(() => _suggesting = true);
    final List<PlaceSuggestion> found = await ref
        .read(placeSearchServiceProvider)
        .suggest(query, sessionToken: _session, near: _searchBias);
    if (!mounted || seq != _suggestSeq) return;
    setState(() {
      _suggesting = false;
      // Only while the user is still in the search box.
      _suggestions = _searchFocus.hasFocus ? found : const <PlaceSuggestion>[];
    });
  }

  void _clearSuggestions() {
    _debounce?.cancel();
    _suggestSeq++;
    if (_suggestions.isEmpty && !_suggesting) return;
    setState(() {
      _suggestions = const <PlaceSuggestion>[];
      _suggesting = false;
    });
  }

  Future<void> _pickSuggestion(PlaceSuggestion suggestion) async {
    _searchFocus.unfocus();
    _clearSuggestions();
    setState(() {
      _query = suggestion.primary;
      _searching = true;
    });
    final Result<GeoPoint> result = await ref
        .read(placeSearchServiceProvider)
        .details(suggestion, sessionToken: _session);
    _session = const Uuid().v4(); // the session ends with a pick
    if (!mounted) return;
    setState(() => _searching = false);
    result.fold(
      onOk: (GeoPoint point) {
        _search.text = suggestion.primary;
        _select(point, fromSearch: true);
      },
      onFailure: (Failure<GeoPoint> failure) => _toast(failure.message),
    );
  }

  Future<void> _runSearch() async {
    final String query = _search.text.trim();
    if (query.isEmpty) return;
    _searchFocus.unfocus();
    _clearSuggestions();

    setState(() {
      _query = query;
      _searching = true;
    });

    final GeoPoint? near = _searchBias;

    final Result<List<GeoPoint>> result =
        await ref.read(placeSearchServiceProvider).search(query, near: near);

    if (!mounted) return;
    setState(() => _searching = false);

    result.fold(
      onOk: (List<GeoPoint> places) {
        if (places.isEmpty) {
          _toast('No places found for "$query".');
          return;
        }
        if (places.length == 1) {
          _select(places.first, fromSearch: true);
          return;
        }
        _showResults(places);
      },
      onFailure: (Failure<List<GeoPoint>> failure) => _toast(failure.message),
    );
  }

  /// [fromSearch] keeps the typed query as a fallback label; a pin dropped by
  /// tapping the map must NOT inherit the previous search text.
  void _select(GeoPoint point, {required bool fromSearch}) {
    setState(() {
      _selected = point;
      if (!fromSearch) _query = '';
    });
    _map?.animateCamera(
      CameraUpdate.newLatLngZoom(LatLng(point.latitude, point.longitude), 15),
    );
  }

  void _selectFromMap(LatLng point) {
    _searchFocus.unfocus();
    _clearSuggestions();
    _select(
      GeoPoint(latitude: point.latitude, longitude: point.longitude),
      fromSearch: false,
    );
  }

  void _showResults(List<GeoPoint> places) {
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (BuildContext context) {
        final Survey s = Survey.of(context);
        return ListView.separated(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 24),
          itemCount: places.length + 1,
          separatorBuilder: (_, int i) => i == 0
              ? const SizedBox(height: 4)
              : Divider(
                  height: 1,
                  indent: 24,
                  endIndent: 24,
                  color: s.hairline,
                ),
          itemBuilder: (BuildContext context, int index) {
            if (index == 0) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Text('${places.length} places', style: s.display(30)),
              );
            }
            final GeoPoint place = places[index - 1];
            return PressScale(
              onTap: () {
                Navigator.of(context).pop();
                _select(place, fromSearch: true);
              },
              semanticLabel: place.displayLabel,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                child: Row(
                  children: <Widget>[
                    Text(
                      twoDigits(index),
                      style:
                          s.mono(11, color: s.signal, weight: FontWeight.w700),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            place.displayLabel,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: s.sans(15, weight: FontWeight.w600),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            place.coordinateLabel,
                            style: s.mono(10, color: s.inkFaint),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _toast(String message) {
    if (!mounted) return;
    showSurveyToast(context, message);
  }

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final LatLng? selected = _selectedLatLng;
    final bool mapsConfigured = ref.watch(mapsConfiguredProvider).value ?? true;
    final double top = MediaQuery.paddingOf(context).top;
    final double bottom = MediaQuery.paddingOf(context).bottom;
    const double cardHeight = 196;
    // Search bar, suggestions and the place card stay a readable width on
    // tablets and in landscape; the map itself fills the screen.
    final double side = readableSide(context, base: 12);

    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: <Widget>[
          GoogleMap(
            initialCameraPosition: CameraPosition(
              target: selected ?? _defaultCenter,
              zoom: selected == null ? 4 : 15,
            ),
            style: s.isDark ? _nightStyle : _paperStyle,
            onMapCreated: (GoogleMapController controller) => _map = controller,
            onCameraMove: (CameraPosition position) => _camera = position,
            onTap: _selectFromMap,
            onLongPress: _selectFromMap,
            myLocationEnabled: _hasLocationPermission,
            myLocationButtonEnabled: false,
            zoomControlsEnabled: false,
            mapToolbarEnabled: false,
            compassEnabled: false,
            // Keeps Google's logo clear of our overlays.
            padding: EdgeInsets.only(
              top: top + 76,
              bottom: (selected == null ? 16 : cardHeight + 16) + bottom,
            ),
            markers: <Marker>{
              if (selected != null)
                Marker(
                  markerId: const MarkerId('selected'),
                  position: selected,
                  icon: BitmapDescriptor.defaultMarkerWithHue(14),
                ),
            },
            circles: <Circle>{
              if (selected != null)
                Circle(
                  circleId: const CircleId('radius'),
                  center: selected,
                  radius: _radius,
                  fillColor: s.signal.withValues(alpha: 0.14),
                  strokeColor: s.signal,
                  strokeWidth: 2,
                ),
            },
          ),

          if (!mapsConfigured) const _MissingKeyNotice(),

          // Top bar: back + search.
          Positioned(
            left: side,
            right: side,
            top: top + 10,
            child: Row(
              children: <Widget>[
                RoundIconButton(
                  icon: Icons.arrow_back_rounded,
                  tooltip: 'Back',
                  filled: true,
                  size: 52,
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Container(
                    height: 52,
                    decoration: BoxDecoration(
                      color: s.surface,
                      borderRadius: BorderRadius.circular(52),
                      border: Border.all(color: s.hairline, width: 1.2),
                    ),
                    child: Row(
                      children: <Widget>[
                        const SizedBox(width: 16),
                        Icon(Icons.search_rounded, color: s.inkMuted, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _search,
                            focusNode: _searchFocus,
                            textInputAction: TextInputAction.search,
                            onChanged: _onQueryChanged,
                            onSubmitted: (_) => _runSearch(),
                            style: s.sans(15),
                            decoration: InputDecoration(
                              filled: false,
                              isCollapsed: true,
                              contentPadding: EdgeInsets.zero,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              hintText: 'Place or coordinates',
                              hintStyle: s.sans(
                                15,
                                weight: FontWeight.w400,
                                color: s.inkFaint,
                              ),
                            ),
                          ),
                        ),
                        AnimatedSwitcher(
                          duration: Survey.quick,
                          child: _searching || _suggesting
                              ? Padding(
                                  key: const ValueKey<String>('busy'),
                                  padding: const EdgeInsets.all(14),
                                  child: SizedBox.square(
                                    dimension: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: s.signal,
                                    ),
                                  ),
                                )
                              : Padding(
                                  key: const ValueKey<String>('go'),
                                  padding: const EdgeInsets.all(5),
                                  child: PressScale(
                                    onTap: _runSearch,
                                    scale: 0.9,
                                    semanticLabel: 'Search',
                                    child: Container(
                                      width: 40,
                                      height: 40,
                                      decoration: BoxDecoration(
                                        color: s.ink,
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(
                                        Icons.arrow_forward_rounded,
                                        size: 18,
                                        color: s.ground,
                                      ),
                                    ),
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                const SettingsButton(size: 52),
              ],
            ),
          ),

          // Suggestions, under the search bar.
          if (_suggestions.isNotEmpty)
            Positioned(
              left: side,
              right: side,
              top: top + 10 + 52 + 8,
              child: _SuggestionList(
                suggestions: _suggestions,
                onPick: _pickSuggestion,
              ),
            ),

          // Locate me.
          AnimatedPositioned(
            duration: Survey.medium,
            curve: Survey.settle,
            right: 16,
            bottom: bottom + (selected == null ? 24 : cardHeight + 30),
            child: Tooltip(
              message: 'Go to my location',
              child: PressScale(
                onTap: _locating ? null : _goToCurrentLocation,
                scale: 0.9,
                semanticLabel: 'Go to my location',
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: s.surface,
                    shape: BoxShape.circle,
                    border: Border.all(color: s.hairline, width: 1.2),
                  ),
                  child: _locating
                      ? Padding(
                          padding: const EdgeInsets.all(17),
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: s.signal,
                          ),
                        )
                      : Icon(Icons.my_location_rounded, color: s.ink),
                ),
              ),
            ),
          ),

          // Hint while nothing is selected.
          if (selected == null)
            Positioned(
              left: 0,
              right: 0,
              bottom: bottom + 40,
              child: IgnorePointer(
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: s.ink,
                      borderRadius: BorderRadius.circular(30),
                    ),
                    child: Text(
                      'TAP THE MAP TO DROP A PIN',
                      style: s.mono(10.5, color: s.ground),
                    ),
                  ),
                ),
              ),
            ),

          // The plot card.
          AnimatedPositioned(
            duration: Survey.slow,
            curve: Survey.settle,
            left: side,
            right: side,
            bottom: selected == null ? -cardHeight - 40 : bottom + 12,
            height: cardHeight,
            child: Panel(
              radius: 30,
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Text(
                        'WAYPOINT',
                        style: s.mono(
                          10,
                          color: s.signal,
                          weight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        'RADIUS ${DistanceUtils.format(_radius).toUpperCase()}',
                        style: s.mono(10, color: s.inkMuted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _selected == null
                        ? ''
                        : _selected!.address.isNotEmpty
                            ? _selected!.address
                            : (_query.isNotEmpty ? _query : 'Dropped pin'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: s.display(30),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _selected?.coordinateLabel ?? '',
                    style: s.mono(10.5, color: s.inkFaint),
                  ),
                  const Spacer(),
                  SignalButton(
                    label: 'Use this place',
                    icon: Icons.check_rounded,
                    height: 54,
                    onPressed: _selected == null
                        ? null
                        : () => context.pop(
                              _selected!.address.isEmpty && _query.isNotEmpty
                                  ? _selected!.copyWith(address: _query)
                                  : _selected,
                            ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shown when the build has no MAPS_API_KEY: the map would otherwise be a
/// blank grey area with no explanation.
class _MissingKeyNotice extends StatelessWidget {
  const _MissingKeyNotice();

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Panel(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text('Map unavailable', style: s.display(30)),
              const SizedBox(height: 8),
              Text(
                'Google Maps is not configured in this build. You can still paste '
                'coordinates like 12.9716, 77.5946 into the search box.',
                textAlign: TextAlign.center,
                style: s.sans(14, weight: FontWeight.w400, color: s.inkMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Paper map: warm, low-chroma, labels in ink. Matches Survey.paper.
const String _paperStyle = '''
[
  {"elementType":"geometry","stylers":[{"color":"#eeeae0"}]},
  {"elementType":"labels.icon","stylers":[{"visibility":"off"}]},
  {"elementType":"labels.text.fill","stylers":[{"color":"#5c615c"}]},
  {"elementType":"labels.text.stroke","stylers":[{"color":"#f8f5ee"}]},
  {"featureType":"administrative","elementType":"geometry.stroke","stylers":[{"color":"#cfc7b3"}]},
  {"featureType":"administrative.locality","elementType":"labels.text.fill","stylers":[{"color":"#171a18"}]},
  {"featureType":"landscape.natural","elementType":"geometry","stylers":[{"color":"#e7e2d4"}]},
  {"featureType":"poi","elementType":"geometry","stylers":[{"color":"#e5e0d3"}]},
  {"featureType":"poi.park","elementType":"geometry","stylers":[{"color":"#dfe3cc"}]},
  {"featureType":"poi","elementType":"labels.text.fill","stylers":[{"color":"#8a8d84"}]},
  {"featureType":"road","elementType":"geometry","stylers":[{"color":"#f8f5ee"}]},
  {"featureType":"road","elementType":"geometry.stroke","stylers":[{"color":"#d8d2c3"}]},
  {"featureType":"road.highway","elementType":"geometry","stylers":[{"color":"#ffffff"}]},
  {"featureType":"road.highway","elementType":"geometry.stroke","stylers":[{"color":"#cfc7b3"}]},
  {"featureType":"road","elementType":"labels.text.fill","stylers":[{"color":"#6f736d"}]},
  {"featureType":"transit.line","elementType":"geometry","stylers":[{"color":"#d8d2c3"}]},
  {"featureType":"transit.station","elementType":"labels.text.fill","stylers":[{"color":"#5c615c"}]},
  {"featureType":"water","elementType":"geometry","stylers":[{"color":"#cdd7d3"}]},
  {"featureType":"water","elementType":"labels.text.fill","stylers":[{"color":"#7d8a86"}]}
]
''';

/// Night map: graphite with faint green, matches Survey.night.
const String _nightStyle = '''
[
  {"elementType":"geometry","stylers":[{"color":"#131816"}]},
  {"elementType":"labels.icon","stylers":[{"visibility":"off"}]},
  {"elementType":"labels.text.fill","stylers":[{"color":"#7d8681"}]},
  {"elementType":"labels.text.stroke","stylers":[{"color":"#0b0e0d"}]},
  {"featureType":"administrative","elementType":"geometry.stroke","stylers":[{"color":"#242c29"}]},
  {"featureType":"administrative.locality","elementType":"labels.text.fill","stylers":[{"color":"#eceee7"}]},
  {"featureType":"landscape.natural","elementType":"geometry","stylers":[{"color":"#151b18"}]},
  {"featureType":"poi","elementType":"geometry","stylers":[{"color":"#161c1a"}]},
  {"featureType":"poi.park","elementType":"geometry","stylers":[{"color":"#17231b"}]},
  {"featureType":"poi","elementType":"labels.text.fill","stylers":[{"color":"#5f6964"}]},
  {"featureType":"road","elementType":"geometry","stylers":[{"color":"#1f2623"}]},
  {"featureType":"road","elementType":"geometry.stroke","stylers":[{"color":"#0b0e0d"}]},
  {"featureType":"road.highway","elementType":"geometry","stylers":[{"color":"#2a3330"}]},
  {"featureType":"road.highway","elementType":"geometry.stroke","stylers":[{"color":"#0b0e0d"}]},
  {"featureType":"road","elementType":"labels.text.fill","stylers":[{"color":"#8a938e"}]},
  {"featureType":"transit.line","elementType":"geometry","stylers":[{"color":"#242c29"}]},
  {"featureType":"transit.station","elementType":"labels.text.fill","stylers":[{"color":"#9ba39e"}]},
  {"featureType":"water","elementType":"geometry","stylers":[{"color":"#0a1412"}]},
  {"featureType":"water","elementType":"labels.text.fill","stylers":[{"color":"#3f5650"}]}
]
''';

/// Search-as-you-type results.
class _SuggestionList extends StatelessWidget {
  const _SuggestionList({required this.suggestions, required this.onPick});

  final List<PlaceSuggestion> suggestions;
  final ValueChanged<PlaceSuggestion> onPick;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final bool fromGoogle =
        suggestions.any((PlaceSuggestion p) => p.placeId.isNotEmpty);
    return Panel(
      radius: 24,
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 4),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.42,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          children: <Widget>[
            for (int i = 0; i < suggestions.length; i++)
              PressScale(
                onTap: () => onPick(suggestions[i]),
                semanticLabel: '${suggestions[i].primary}, '
                    '${suggestions[i].secondary}',
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    border: i == suggestions.length - 1
                        ? null
                        : Border(bottom: BorderSide(color: s.hairline)),
                  ),
                  child: Row(
                    children: <Widget>[
                      Icon(
                        suggestions[i].point != null
                            ? Icons.my_location_rounded
                            : Icons.place_outlined,
                        size: 20,
                        color: s.signal,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              suggestions[i].primary,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: s.sans(15, weight: FontWeight.w600),
                            ),
                            if (suggestions[i].secondary.isNotEmpty)
                              Text(
                                suggestions[i].secondary,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: s.sans(
                                  12.5,
                                  weight: FontWeight.w400,
                                  color: s.inkMuted,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (fromGoogle)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
                child: Text(
                  'SUGGESTIONS BY GOOGLE',
                  style: s.mono(9, color: s.inkFaint),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
