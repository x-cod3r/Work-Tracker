import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../core/config/app_config.dart';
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

/// Renders native Google Maps SDK on Android when GOOGLE_MAPS_API_KEY is
/// configured, and falls back to an interactive Cairo & Giza pin board when
/// running without an API key or in widget tests.
class _TeamMapView extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final canUseGoogleMaps =
        !kIsWeb && Platform.isAndroid && AppConfig.isGoogleMapsConfigured;

    if (canUseGoogleMaps) {
      final initialCenter = hqs.isNotEmpty
          ? LatLng(hqs.first.lat, hqs.first.lng)
          : const LatLng(30.0080, 31.2357);

      final markers = <Marker>{
        for (final hq in hqs)
          Marker(
            markerId: MarkerId('hq_${hq.id}'),
            position: LatLng(hq.lat, hq.lng),
            icon: BitmapDescriptor.defaultMarkerWithHue(
              BitmapDescriptor.hueAzure,
            ),
            infoWindow: InfoWindow(
              title: hq.name,
              snippet: 'HQ Geofence (${hq.radiusM} m radius)',
            ),
          ),
        for (final s in staff)
          if (s.hasLocation)
            Marker(
              markerId: MarkerId('staff_${s.id}'),
              position: LatLng(s.lastLat!, s.lastLng!),
              icon: BitmapDescriptor.defaultMarkerWithHue(
                s.hasSpoofingFlag
                    ? BitmapDescriptor.hueRed
                    : BitmapDescriptor.hueGreen,
              ),
              infoWindow: InfoWindow(
                title: s.name,
                snippet:
                    '${shiftByStaff[s.id]?.status.label ?? 'Scheduled'} • ${TimeUtils.relativeAge(s.lastLocationAt)}',
                onTap: () => onSelectStaff(s),
              ),
            ),
      };

      final circles = <Circle>{
        for (final hq in hqs)
          Circle(
            circleId: CircleId('hq_circle_${hq.id}'),
            center: LatLng(hq.lat, hq.lng),
            radius: hq.radiusM.toDouble(),
            fillColor: AppTheme.primaryTeal.withValues(alpha: 0.14),
            strokeColor: AppTheme.primaryTeal,
            strokeWidth: 2,
          ),
        for (final s in staff)
          if (s.hasLocation && s.lastAccuracyM != null)
            Circle(
              circleId: CircleId('acc_${s.id}'),
              center: LatLng(s.lastLat!, s.lastLng!),
              radius: s.lastAccuracyM!,
              fillColor: AppTheme.infoBlue.withValues(alpha: 0.12),
              strokeColor: AppTheme.infoBlue,
              strokeWidth: 1,
            ),
      };

      return GoogleMap(
        initialCameraPosition: CameraPosition(target: initialCenter, zoom: 11.5),
        markers: markers,
        circles: circles,
        myLocationButtonEnabled: false,
      );
    }

    // Interactive Cairo & Giza map preview fallback when API key is not set
    final positioned = staff.where((s) => s.hasLocation).toList();
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.infoBlue.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: AppTheme.infoBlue.withValues(alpha: 0.25),
              ),
            ),
            child: const Row(
              children: [
                Icon(Icons.map_outlined, color: AppTheme.infoBlue),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Google Maps SDK is wired for Android builds. Supply --dart-define=GOOGLE_MAPS_API_KEY=... for live map tiles; showing Cairo & Giza coordinate overview below.',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: ListView(
              children: [
                for (final hq in hqs)
                  Card(
                    color: const Color(0xFFF0FDFA),
                    child: ListTile(
                      leading: const CircleAvatar(
                        backgroundColor: AppTheme.primaryTeal,
                        child: Icon(Icons.apartment, color: Colors.white),
                      ),
                      title: Text(
                        hq.name,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        'HQ Geofence: ${hq.radiusM} m • (${hq.lat.toStringAsFixed(4)}, ${hq.lng.toStringAsFixed(4)})',
                      ),
                    ),
                  ),
                for (final s in positioned)
                  Card(
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: s.hasSpoofingFlag
                            ? AppTheme.dangerRed
                            : AppTheme.infoBlue,
                        child: const Icon(
                          Icons.person_pin_circle,
                          color: Colors.white,
                        ),
                      ),
                      title: Text(
                        s.name,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        '${s.lastLat!.toStringAsFixed(4)}, ${s.lastLng!.toStringAsFixed(4)} • ±${s.lastAccuracyM?.round() ?? 0} m • ${TimeUtils.relativeAge(s.lastLocationAt)}',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => onSelectStaff(s),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
