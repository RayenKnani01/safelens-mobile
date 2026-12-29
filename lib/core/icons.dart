import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'theme.dart';

/// Icône de l'interface : celle d'Apple sur iPhone quand elle existe, celle de Material ailleurs.
/// S'utilise comme [Icon], avec l'icône Material.
class AppIcon extends StatelessWidget {
  const AppIcon(this.icon, {super.key, this.size, this.color, this.semanticLabel});

  final IconData? icon;
  final double? size;
  final Color? color;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => Icon(native(icon), size: size, color: color, semanticLabel: semanticLabel);

  static IconData? native(IconData? i) => isIos && i != null ? (_apple[i] ?? i) : i;

  static final Map<IconData, IconData> _apple = {
    // Navigation
    Icons.arrow_back_rounded: CupertinoIcons.back,
    Icons.arrow_forward_rounded: CupertinoIcons.arrow_right,
    Icons.chevron_right_rounded: CupertinoIcons.chevron_forward,
    Icons.close_rounded: CupertinoIcons.xmark,
    Icons.add_rounded: CupertinoIcons.add,
    Icons.remove_rounded: CupertinoIcons.minus,
    Icons.search_rounded: CupertinoIcons.search,
    Icons.refresh_rounded: CupertinoIcons.arrow_clockwise,
    Icons.refresh: CupertinoIcons.arrow_clockwise,
    Icons.replay_rounded: CupertinoIcons.arrow_counterclockwise,
    Icons.open_in_new_rounded: CupertinoIcons.arrow_up_right_square,
    Icons.content_copy_rounded: CupertinoIcons.doc_on_doc,
    Icons.dark_mode_outlined: CupertinoIcons.moon_fill,
    Icons.home_outlined: CupertinoIcons.house,
    Icons.home_rounded: CupertinoIcons.house_fill,
    Icons.assignment_turned_in_outlined: CupertinoIcons.checkmark_square,
    Icons.assignment_turned_in_rounded: CupertinoIcons.checkmark_square_fill,
    Icons.notifications_none_rounded: CupertinoIcons.bell,
    Icons.notifications_rounded: CupertinoIcons.bell_fill,
    Icons.notifications_off_outlined: CupertinoIcons.bell_slash,
    Icons.person_outline_rounded: CupertinoIcons.person,
    Icons.person_outline: CupertinoIcons.person,
    Icons.person_rounded: CupertinoIcons.person_fill,
    Icons.person_add_alt_1_rounded: CupertinoIcons.person_add,
    Icons.groups_rounded: CupertinoIcons.person_2_fill,
    // Actions
    Icons.send_rounded: CupertinoIcons.paperplane_fill,
    Icons.check_rounded: CupertinoIcons.checkmark,
    Icons.check_circle_rounded: CupertinoIcons.checkmark_circle_fill,
    Icons.check_circle_outline: CupertinoIcons.checkmark_circle,
    Icons.check_circle_outline_rounded: CupertinoIcons.checkmark_circle,
    Icons.task_alt_rounded: CupertinoIcons.checkmark_circle,
    Icons.circle_outlined: CupertinoIcons.circle,
    Icons.block_rounded: CupertinoIcons.nosign,
    Icons.remove_circle_outline_rounded: CupertinoIcons.minus_circle,
    Icons.delete_outline_rounded: CupertinoIcons.trash,
    Icons.edit_outlined: CupertinoIcons.pencil,
    Icons.edit_note_rounded: CupertinoIcons.square_pencil,
    Icons.draw_rounded: CupertinoIcons.signature,
    Icons.logout_rounded: CupertinoIcons.square_arrow_right,
    Icons.link_rounded: CupertinoIcons.link,
    Icons.add_task_rounded: CupertinoIcons.checkmark_circle,
    // Photo, voix, médias
    Icons.photo_camera_rounded: CupertinoIcons.camera_fill,
    Icons.photo_camera_outlined: CupertinoIcons.camera,
    Icons.add_a_photo_rounded: CupertinoIcons.camera_fill,
    Icons.cameraswitch_rounded: CupertinoIcons.camera_rotate,
    Icons.photo_library_outlined: CupertinoIcons.photo_on_rectangle,
    Icons.photo_library_rounded: CupertinoIcons.photo_fill_on_rectangle_fill,
    Icons.mic_rounded: CupertinoIcons.mic_fill,
    Icons.record_voice_over_rounded: CupertinoIcons.mic_fill,
    Icons.stop_rounded: CupertinoIcons.stop_fill,
    Icons.play_arrow_rounded: CupertinoIcons.play_fill,
    Icons.graphic_eq_rounded: CupertinoIcons.waveform,
    Icons.hearing_rounded: CupertinoIcons.ear,
    // Urgence
    Icons.call_rounded: CupertinoIcons.phone_fill,
    Icons.campaign_rounded: CupertinoIcons.speaker_3_fill,
    Icons.hourglass_empty_rounded: CupertinoIcons.hourglass,
    // Messages
    Icons.warning_amber_rounded: CupertinoIcons.exclamationmark_triangle,
    Icons.warning_amber_outlined: CupertinoIcons.exclamationmark_triangle,
    Icons.warning_amber: CupertinoIcons.exclamationmark_triangle,
    Icons.error_outline_rounded: CupertinoIcons.exclamationmark_circle,
    Icons.priority_high_rounded: CupertinoIcons.exclamationmark,
    Icons.report_outlined: CupertinoIcons.exclamationmark_octagon,
    Icons.report_gmailerrorred_outlined: CupertinoIcons.exclamationmark_octagon,
    Icons.running_with_errors_rounded: CupertinoIcons.clock_fill,
    Icons.info_outline: CupertinoIcons.info_circle,
    Icons.info_outline_rounded: CupertinoIcons.info_circle,
    Icons.wifi_off_rounded: CupertinoIcons.wifi_slash,
    Icons.wifi_find_rounded: CupertinoIcons.wifi,
    Icons.cloud_outlined: CupertinoIcons.cloud,
    Icons.cloud_upload_outlined: CupertinoIcons.cloud_upload,
    Icons.cloud_upload_rounded: CupertinoIcons.cloud_upload_fill,
    // Compte et sécurité
    Icons.mail_outline_rounded: CupertinoIcons.mail,
    Icons.lock_outline_rounded: CupertinoIcons.lock,
    Icons.lock_rounded: CupertinoIcons.lock_fill,
    Icons.phonelink_lock_rounded: CupertinoIcons.lock_shield,
    Icons.visibility_outlined: CupertinoIcons.eye,
    Icons.visibility_off_outlined: CupertinoIcons.eye_slash,
    Icons.remove_red_eye_rounded: CupertinoIcons.eye_fill,
    Icons.verified_user_rounded: CupertinoIcons.checkmark_shield_fill,
    Icons.verified_rounded: CupertinoIcons.checkmark_seal_fill,
    Icons.verified_outlined: CupertinoIcons.checkmark_seal,
    Icons.shield_rounded: CupertinoIcons.shield_fill,
    Icons.health_and_safety_rounded: CupertinoIcons.shield_fill,
    Icons.manage_accounts_outlined: CupertinoIcons.person_crop_circle,
    Icons.badge_outlined: CupertinoIcons.person_crop_rectangle,
    Icons.translate_rounded: CupertinoIcons.globe,
    Icons.back_hand_outlined: CupertinoIcons.hand_raised,
    Icons.back_hand_rounded: CupertinoIcons.hand_raised_fill,
    Icons.smartphone_rounded: CupertinoIcons.device_phone_portrait,
    Icons.computer_rounded: CupertinoIcons.desktopcomputer,
    Icons.dns_outlined: CupertinoIcons.desktopcomputer,
    // Lieux et dates
    Icons.place_outlined: CupertinoIcons.location,
    Icons.place_rounded: CupertinoIcons.location_solid,
    Icons.my_location_rounded: CupertinoIcons.location_fill,
    Icons.near_me_outlined: CupertinoIcons.location,
    Icons.map_rounded: CupertinoIcons.map_fill,
    Icons.map_outlined: CupertinoIcons.map,
    Icons.add_location_alt_rounded: CupertinoIcons.map_pin_ellipse,
    Icons.business_rounded: CupertinoIcons.building_2_fill,
    Icons.apartment_rounded: CupertinoIcons.building_2_fill,
    Icons.event_outlined: CupertinoIcons.calendar,
    Icons.calendar_today_rounded: CupertinoIcons.calendar,
    Icons.edit_calendar_rounded: CupertinoIcons.calendar_badge_plus,
    Icons.schedule_rounded: CupertinoIcons.clock,
    Icons.alarm_rounded: CupertinoIcons.alarm,
    Icons.timeline_rounded: CupertinoIcons.list_bullet_indent,
    // Rapports et listes
    Icons.description_outlined: CupertinoIcons.doc_text,
    Icons.notes_rounded: CupertinoIcons.text_alignleft,
    Icons.assignment_outlined: CupertinoIcons.doc_text,
    Icons.assignment_rounded: CupertinoIcons.doc_text_fill,
    Icons.assignment_ind_outlined: CupertinoIcons.person_crop_square,
    Icons.assignment_return_outlined: CupertinoIcons.arrow_uturn_left_square,
    Icons.checklist_rounded: CupertinoIcons.checkmark_rectangle_fill,
    Icons.fact_check_rounded: CupertinoIcons.checkmark_rectangle_fill,
    Icons.inbox_outlined: CupertinoIcons.tray,
    Icons.inventory_2_rounded: CupertinoIcons.cube_box_fill,
    Icons.insights_rounded: CupertinoIcons.graph_square,
    Icons.broken_image_outlined: CupertinoIcons.photo,
    // Dangers
    Icons.local_fire_department_rounded: CupertinoIcons.flame_fill,
    Icons.local_fire_department_outlined: CupertinoIcons.flame,
    Icons.water_drop_outlined: CupertinoIcons.drop,
    Icons.opacity: CupertinoIcons.drop_fill,
    Icons.bolt_rounded: CupertinoIcons.bolt_fill,
    Icons.bolt_outlined: CupertinoIcons.bolt,
    Icons.air_rounded: CupertinoIcons.wind,
    Icons.thermostat_rounded: CupertinoIcons.thermometer_sun,
    Icons.grain_rounded: CupertinoIcons.sun_dust,
    Icons.wb_sunny_rounded: CupertinoIcons.sun_max_fill,
    Icons.build_rounded: CupertinoIcons.wrench_fill,
    Icons.sensors_rounded: CupertinoIcons.antenna_radiowaves_left_right,
  };
}
