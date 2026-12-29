import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/time_utils.dart';
import '../../core/widgets/status_badge.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/models.dart';
import '../../providers/app_providers.dart';
import '../notifications/notifications_screen.dart';
import 'staff_detail_screen.dart';

enum _BoardFilter { all, onShift, late, attention, cairo, giza }

class TeamBoardScreen extends ConsumerStatefulWidget {
  const TeamBoardScreen({super.key});

  @override
  ConsumerState<TeamBoardScreen> createState() => _TeamBoardScreenState();
}

class _TeamBoardScreenState extends ConsumerState<TeamBoardScreen> {
  _BoardFilter _filter = _BoardFilter.all;
  bool _showMap = false;
  bool _pingingAll = false;
  final Set<String> _pingingStaffIds = {};

  Future<void> _pingOne(UserProfile staff) async {
    setState(() => _pingingStaffIds.add(staff.id));
    try {
      final result = await ref.read(repositoryProvider).pingStaff(staff.id);
      ref.read(dataRefreshProvider.notifier).bump();
      if (!mounted) return;
      final msg = result.status == PingStatus.answered
          ? 'Ping answered by ${staff.name}: updated just now.'
          : 'Ping status for ${staff.name}: ${result.status.label}'
              '${result.errorDetail != null ? ' — ${result.errorDetail}' : ''}';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: result.status.isFailure
              ? AppTheme.dangerRed
              : AppTheme.primaryTeal,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Bad state: ', '')),
          backgroundColor: AppTheme.dangerRed,
        ),
      );
    } finally {
      if (mounted) setState(() => _pingingStaffIds.remove(staff.id));
    }
  }

  Future<void> _pingAll() async {
    setState(() => _pingingAll = true);
    try {
      final results = await ref.read(repositoryProvider).pingAllOnShift();
      ref.read(dataRefreshProvider.notifier).bump();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Pinged ${results.length} active staff member(s) on shift.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Bad state: ', '')),
          backgroundColor: AppTheme.dangerRed,
        ),
      );
    } finally {
      if (mounted) setState(() => _pingingAll = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final staffAsync = ref.watch(teamStaffProvider);
    final shiftsAsync = ref.watch(shiftsProvider);
    final visitsAsync = ref.watch(visitsProvider);
    final pingsAsync = ref.watch(recentPingsProvider);
    final hqsAsync = ref.watch(hqLocationsProvider);
    final unread = ref.watch(unreadNotificationsCountProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Live Team Board'),
        actions: [
          IconButton(
            tooltip: _showMap ? 'Show List' : 'Show Map',
            onPressed: () => setState(() => _showMap = !_showMap),
            icon: Icon(_showMap ? Icons.view_list_rounded : Icons.map_outlined),
          ),
          IconButton(
            tooltip: 'Notifications',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const NotificationsScreen()),
            ),
            icon: Badge(
              isLabelVisible: unread > 0,
              label: Text('$unread'),
              child: const Icon(Icons.notifications_outlined),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: FilledButton.tonalIcon(
              key: const Key('ping_all_button'),
              onPressed: _pingingAll ? null : _pingAll,
              icon: _pingingAll
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.radar, size: 18),
              label: const Text('Ping All'),
            ),
          ),
        ],
      ),
      body: staffAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error loading team: $e')),
        data: (staffList) {
          final shifts = shiftsAsync.value ?? const <Shift>[];
          final visits = visitsAsync.value ?? const <Visit>[];
          final pings = pingsAsync.value ?? const <PingRequest>[];
          final hqs = hqsAsync.value ?? const <HqLocation>[];

          final shiftByStaff = <String, Shift>{};
          for (final s in shifts) {
            shiftByStaff.putIfAbsent(s.staffId, () => s);
          }

          final activeVisitByStaff = <String, Visit>{};
          for (final v in visits) {
            if (!v.status.isTerminal) {
              activeVisitByStaff.putIfAbsent(v.staffId, () => v);
            }
          }

          final lastPingByStaff = <String, PingRequest>{};
          for (final p in pings) {
            lastPingByStaff.putIfAbsent(p.staffId, () => p);
          }

          final onShiftCount = staffList
              .where((s) => shiftByStaff[s.id]?.isActive == true)
              .length;
          final lateCount = staffList
              .where((s) => shiftByStaff[s.id]?.isLate == true)
              .length;
          final attentionCount = staffList.where((s) {
            final sh = shiftByStaff[s.id];
            return s.needsAttention || (sh?.isLate == true);
          }).length;

          final filtered = staffList.where((s) {
            final sh = shiftByStaff[s.id];
            final visit = activeVisitByStaff[s.id];
            switch (_filter) {
              case _BoardFilter.all:
                return true;
              case _BoardFilter.onShift:
                return sh?.isActive == true;
              case _BoardFilter.late:
                return sh?.isLate == true;
              case _BoardFilter.attention:
                return s.needsAttention || (sh?.isLate == true);
              case _BoardFilter.cairo:
                return (visit?.area.toLowerCase().contains('cairo') ?? false) ||
                    (s.lastLng != null && s.lastLng! >= 31.23);
              case _BoardFilter.giza:
                return (visit?.area.toLowerCase().contains('giza') ?? false) ||
                    (s.lastLng != null && s.lastLng! < 31.23);
            }
          }).toList();

          return Column(
            children: [
              // Summary strip
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                child: Row(
                  children: [
                    _KpiChip(
                      label: 'On Shift',
                      value: '$onShiftCount/${staffList.length}',
                      color: AppTheme.primaryTeal,
                    ),
                    const SizedBox(width: 8),
                    _KpiChip(
                      label: 'Late',
                      value: '$lateCount',
                      color: AppTheme.accentAmber,
                    ),
                    const SizedBox(width: 8),
                    _KpiChip(
                      label: 'Attention',
                      value: '$attentionCount',
                      color: AppTheme.dangerRed,
                    ),
                  ],
                ),
              ),
              // Filter bar
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  children: [
                    for (final f in _BoardFilter.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(_filterLabel(f)),
                          selected: _filter == f,
                          onSelected: (_) => setState(() => _filter = f),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Expanded(
                child: _showMap
                    ? _TeamMapView(
                        staff: filtered,
                        hqs: hqs,
                        shiftByStaff: shiftByStaff,
                        onSelectStaff: (s) => _openDetail(s),
                      )
                    : RefreshIndicator(
                        onRefresh: () async =>
                            ref.read(dataRefreshProvider.notifier).bump(),
                        child: filtered.isEmpty
                            ? const Center(
                                child: Text('No staff match this filter.'),
                              )
                            : ListView.builder(
                                padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
                                itemCount: filtered.length,
                                itemBuilder: (context, i) {
                                  final staff = filtered[i];
                                  return _StaffBoardCard(
                                    staff: staff,
                                    shift: shiftByStaff[staff.id],
                                    activeVisit: activeVisitByStaff[staff.id],
                                    lastPing: lastPingByStaff[staff.id],
                                    pinging: _pingingStaffIds.contains(staff.id),
                                    onPing: () => _pingOne(staff),
                                    onTap: () => _openDetail(staff),
                                  );
                                },
                              ),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _openDetail(UserProfile staff) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => StaffDetailScreen(staffId: staff.id)),
    );
  }

  String _filterLabel(_BoardFilter f) => switch (f) {
        _BoardFilter.all => 'All',
        _BoardFilter.onShift => 'On Shift',
        _BoardFilter.late => 'Late',
        _BoardFilter.attention => 'Needs Attention',
        _BoardFilter.cairo => 'Cairo',
        _BoardFilter.giza => 'Giza',
      };
}

class _KpiChip extends StatelessWidget {
  const _KpiChip({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppTheme.cardBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
            Text(
              label,
              style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
            ),
          ],
        ),
      ),
    );
  }
}

class _StaffBoardCard extends StatelessWidget {
  const _StaffBoardCard({
    required this.staff,
    required this.shift,
    required this.activeVisit,
    required this.lastPing,
    required this.pinging,
    required this.onPing,
    required this.onTap,
  });

  final UserProfile staff;
  final Shift? shift;
  final Visit? activeVisit;
  final PingRequest? lastPing;
  final bool pinging;
  final VoidCallback onPing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shiftStatus = shift?.status ?? ShiftStatus.scheduled;
    final canPing = shift?.isActive == true && staff.hasConsented;

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    backgroundColor:
                        AppTheme.primaryTeal.withValues(alpha: 0.14),
                    child: Text(
                      staff.name.substring(0, 1).toUpperCase(),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: AppTheme.primaryTeal,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          staff.name,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          activeVisit != null
                              ? '${activeVisit!.status.label} • ${activeVisit!.area} (${activeVisit!.patientRef})'
                              : (shift != null
                                  ? 'Shift ${TimeUtils.formatHm(shift!.plannedStart)}–${TimeUtils.formatHm(shift!.plannedEnd)}'
                                  : 'No shift scheduled today'),
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  FilledButton.tonalIcon(
                    key: Key('ping_btn_${staff.id}'),
                    onPressed: (!canPing || pinging) ? null : onPing,
                    icon: pinging
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.my_location, size: 16),
                    label: const Text('Ping'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  StatusBadge(
                    label: shiftStatus.label,
                    color: StatusBadge.forShiftStatus(shiftStatus),
                  ),
                  if (shift?.isLate == true)
                    StatusBadge(
                      label: 'Late ${shift!.lateMinutes}m',
                      color: AppTheme.accentAmber,
                      icon: Icons.schedule,
                    ),
                  if (staff.lastIsMock)
                    const StatusBadge(
                      label: 'Mock GPS',
                      color: AppTheme.dangerRed,
                      icon: Icons.gpp_maybe,
                    ),
                  if (staff.lastImpossibleTravel)
                    const StatusBadge(
                      label: 'Impossible Travel',
                      color: AppTheme.dangerRed,
                      icon: Icons.speed,
                    ),
                  if (staff.isLowBattery)
                    StatusBadge(
                      label: 'Low Battery ${staff.lastBatteryPct}%',
                      color: AppTheme.accentAmber,
                      icon: Icons.battery_alert,
                    ),
                  if (staff.deviceHealth.needsAttention)
                    const StatusBadge(
                      label: 'Location Off / Permission',
                      color: AppTheme.dangerRed,
                      icon: Icons.location_off,
                    ),
                  if (!staff.hasConsented)
                    const StatusBadge(
                      label: 'Awaiting Consent',
                      color: Color(0xFF64748B),
                      icon: Icons.privacy_tip_outlined,
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Icon(
                    Icons.place_outlined,
                    size: 15,
                    color: Color(0xFF64748B),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      staff.hasLocation
                          ? '${TimeUtils.relativeAge(staff.lastLocationAt)} • ±${staff.lastAccuracyM?.round() ?? 0} m'
                          : 'No location recorded',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF475569),
                      ),
                    ),
                  ),
                  if (staff.lastBatteryPct != null) ...[
                    Icon(
                      staff.isLowBattery
                          ? Icons.battery_1_bar
                          : Icons.battery_std,
                      size: 15,
                      color: staff.isLowBattery
                          ? AppTheme.dangerRed
                          : const Color(0xFF64748B),
                    ),
                    Text(
                      '${staff.lastBatteryPct}%',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF475569),
                      ),
                    ),
                  ],
                  if (lastPing != null) ...[
                    const SizedBox(width: 10),
                    Text(
                      'Ping: ${lastPing!.status.label}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: lastPing!.status.isFailure
                            ? AppTheme.dangerRed
                            : AppTheme.successGreen,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Interactive OpenStreetMap view (zero API keys / zero billing required).
/// Displays HQ 500 m geofence circles, staff markers, and GPS accuracy circles.
class _TeamMapView extends StatefulWidget {
  const _TeamMapView({
    required this.staff,
    required this.hqs,
    required this.shiftByStaff,
    required this.onSelectStaff,
  });

  final List<UserProfile> staff;
  final List<HqLocation> hqs;
  final Map<String, Shift> shiftByStaff;
  final ValueChanged<UserProfile> onSelectStaff;

  @override
  State<_TeamMapView> createState() => _TeamMapViewState();
}

class _TeamMapViewState extends State<_TeamMapView> {
  final MapController _mapController = MapController();

  LatLng get _initialCenter => widget.hqs.isNotEmpty
      ? LatLng(widget.hqs.first.lat, widget.hqs.first.lng)
      : const LatLng(30.0080, 31.2357);

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final positioned = widget.staff.where((s) => s.hasLocation).toList();

    final circles = <CircleMarker>[
      for (final hq in widget.hqs)
        CircleMarker(
          point: LatLng(hq.lat, hq.lng),
          radius: hq.radiusM.toDouble(),
          useRadiusInMeter: true,
          color: AppTheme.primaryTeal.withValues(alpha: 0.14),
          borderColor: AppTheme.primaryTeal,
          borderStrokeWidth: 2,
        ),
      for (final s in positioned)
        if (s.lastAccuracyM != null && s.lastAccuracyM! > 0)
          CircleMarker(
            point: LatLng(s.lastLat!, s.lastLng!),
            radius: s.lastAccuracyM!,
            useRadiusInMeter: true,
            color: (s.hasSpoofingFlag ? AppTheme.dangerRed : AppTheme.infoBlue)
                .withValues(alpha: 0.15),
            borderColor:
                s.hasSpoofingFlag ? AppTheme.dangerRed : AppTheme.infoBlue,
            borderStrokeWidth: 1.5,
          ),
    ];

    final markers = <Marker>[
      for (final hq in widget.hqs)
        Marker(
          point: LatLng(hq.lat, hq.lng),
          width: 150,
          height: 54,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppTheme.primaryDark,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${hq.name} (${hq.radiusM}m)',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Icon(
                Icons.apartment_rounded,
                color: AppTheme.primaryTeal,
                size: 26,
              ),
            ],
          ),
        ),
      for (final s in positioned)
        Marker(
          point: LatLng(s.lastLat!, s.lastLng!),
          width: 136,
          height: 60,
          child: GestureDetector(
            onTap: () => widget.onSelectStaff(s),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: s.hasSpoofingFlag
                        ? AppTheme.dangerRed
                        : (widget.shiftByStaff[s.id]?.status ==
                                ShiftStatus.checkedIn
                            ? AppTheme.primaryTeal
                            : AppTheme.infoBlue),
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x33000000),
                        blurRadius: 4,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Text(
                    s.name.split(' ').first,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Icon(
                  Icons.location_on,
                  size: 28,
                  color: s.hasSpoofingFlag
                      ? AppTheme.dangerRed
                      : (widget.shiftByStaff[s.id]?.status ==
                              ShiftStatus.checkedIn
                          ? AppTheme.primaryTeal
                          : AppTheme.infoBlue),
                ),
              ],
            ),
          ),
        ),
    ];

    return Stack(
      children: [
        FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            initialCenter: _initialCenter,
            initialZoom: 11.8,
            minZoom: 5,
            maxZoom: 18,
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.worktracker.work_tracker',
            ),
            CircleLayer(circles: circles),
            MarkerLayer(markers: markers),
          ],
        ),
        Positioned(
          top: 12,
          right: 12,
          child: Column(
            children: [
              FloatingActionButton.small(
                heroTag: 'map_recenter_hq',
                tooltip: 'Center on HQ',
                onPressed: () => _mapController.move(_initialCenter, 13.5),
                child: const Icon(Icons.apartment),
              ),
              const SizedBox(height: 8),
              FloatingActionButton.small(
                heroTag: 'map_zoom_in',
                tooltip: 'Zoom in',
                onPressed: () => _mapController.move(
                  _mapController.camera.center,
                  _mapController.camera.zoom + 1,
                ),
                child: const Icon(Icons.add),
              ),
              const SizedBox(height: 6),
              FloatingActionButton.small(
                heroTag: 'map_zoom_out',
                tooltip: 'Zoom out',
                onPressed: () => _mapController.move(
                  _mapController.camera.center,
                  _mapController.camera.zoom - 1,
                ),
                child: const Icon(Icons.remove),
              ),
            ],
          ),
        ),
        Positioned(
          left: 10,
          bottom: 10,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.9),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              '© OpenStreetMap contributors • ${positioned.length} staff located',
              style: const TextStyle(fontSize: 11, color: Color(0xFF334155)),
            ),
          ),
        ),
      ],
    );
  }
}
