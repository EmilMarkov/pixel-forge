@tool
class_name PFHitboxDefinition
extends Resource
## Декларативное описание боевого Hitbox (Pixel Forge v5.1, §§14, 18-24).
## Неизменяемый Resource — безопасно разделяется между десятками акторов.
## Поддерживает Circle, Rectangle, Capsule, Segment, Polygon, Multi-Primitive и Multi-Segment Swept Hitboxes.

enum ShapeType {
	CIRCLE = 0,
	RECTANGLE = 1,
	CAPSULE = 2,
	SEGMENT = 3,
	POLYGON = 4,
}

enum AttachmentMode {
	STATIC_WORLD = 0,
	ATTACHED_LOCAL = 1,
	SOCKET_BASED = 2,
	BONE_BASED = 3,
	SWEPT_SOCKET_PAIR = 4,
	PERSISTENT_AREA = 5,
	PROJECTILE = 6,
	PROCEDURAL_LIMB = 7,
}

enum GeometrySourcePolicy {
	LOGICAL_POSE = 0,          ## Авторитетная логическая поза (не зависит от Angle Atlas и пиксельной квантизации!)
	ART_AUTHORED_TRACK = 1,    ## Явно выбранная автором геометрия размеченных художественных кадров
	PROCEDURAL_SOLVED_IK = 2,  ## Фактическая решённая геометрия конечностей процедурного существа
}

@export var hitbox_id: String = "weapon_main"
@export var hit_group: String = "main"
@export var activation_window_id: String = ""
@export var priority: int = 10

@export_group("Geometry & Attachment")
@export var shape_type: ShapeType = ShapeType.CAPSULE
@export var attachment_mode: AttachmentMode = AttachmentMode.SWEPT_SOCKET_PAIR
@export var geometry_source_policy: GeometrySourcePolicy = GeometrySourcePolicy.LOGICAL_POSE
@export var local_offset: Vector2 = Vector2(22.0, -16.0)
@export var local_rotation_deg: float = 0.0
@export var radius_px: float = 7.0
@export var rect_size_px: Vector2 = Vector2(28.0, 14.0)
@export var capsule_height_px: float = 24.0
@export var segment_start_local: Vector2 = Vector2(4.0, -16.0)
@export var segment_end_local: Vector2 = Vector2(30.0, -16.0)
@export var polygon_points: PackedVector2Array = PackedVector2Array()
@export var flip_x_with_facing: bool = true

@export_group("Socket / Limb Swept Pair")
@export var socket_start_name: String = "item_root"
@export var socket_end_name: String = "item_tip"
@export var fallback_length_px: float = 24.0
@export var procedural_limb_index: int = 0
@export var enable_swept_detection: bool = true
@export_range(0.5, 16.0, 0.5) var max_geometric_error_px: float = 2.0
@export_range(1, 32, 1) var max_sweep_substeps: int = 12
@export_range(32.0, 512.0, 8.0) var teleport_guard_distance_px: float = 160.0

@export_group("Multi-Segment & Compound Primitives")
## Дополнительные сегменты для копий, хлыстов, хвостов, цепей, двуручного оружия (§24) без создания отдельных Ability Instances.
## Формат каждого Dictionary: { "hitbox_id": String, "socket_start": String, "socket_end": String, "radius_px": float, "damage_multiplier": float, "hit_group": String, "priority": int }
@export var extra_segments: Array[Dictionary] = []

@export_group("Collision & Filtering")
@export_flags_2d_physics var collision_mask: int = 0xFFFFFFFF
@export_flags_2d_physics var collision_layer: int = 0
@export var collide_with_areas: bool = true
@export var collide_with_bodies: bool = true
@export var team_policy: PFTargetingQuery2D.TeamPolicy = PFTargetingQuery2D.TeamPolicy.ENEMIES_ONLY
@export var required_target_tags: PackedStringArray = PackedStringArray()
@export var blocked_target_tags: PackedStringArray = PackedStringArray(["state.dead"])
@export var allowed_hurtbox_regions: PackedStringArray = PackedStringArray()
@export var blocked_hurtbox_regions: PackedStringArray = PackedStringArray()
@export var damage_multiplier: float = 1.0
@export var damage_profile_override: Resource = null


func build_godot_shape(segment_length_override: float = -1.0) -> Shape2D:
	match shape_type:
		ShapeType.CIRCLE:
			var c := CircleShape2D.new()
			c.radius = maxf(1.0, radius_px)
			return c
		ShapeType.RECTANGLE:
			var r := RectangleShape2D.new()
			r.size = Vector2(maxf(2.0, rect_size_px.x), maxf(2.0, rect_size_px.y))
			return r
		ShapeType.CAPSULE, ShapeType.SEGMENT:
			var cap := CapsuleShape2D.new()
			var r_val: float = maxf(1.0, radius_px)
			var seg_len: float = segment_length_override if segment_length_override >= 0.0 else (
				segment_start_local.distance_to(segment_end_local) if shape_type == ShapeType.SEGMENT else maxf(0.0, capsule_height_px - r_val * 2.0)
			)
			cap.radius = r_val
			cap.height = maxf(r_val * 2.0 + 0.01, seg_len + r_val * 2.0)
			return cap
		ShapeType.POLYGON:
			var poly := ConvexPolygonShape2D.new()
			if polygon_points.size() >= 3:
				poly.points = polygon_points
			else:
				poly.points = PackedVector2Array([Vector2(-8, -6), Vector2(8, -6), Vector2(8, 6), Vector2(-8, 6)])
			return poly
	var fallback := CircleShape2D.new()
	fallback.radius = maxf(1.0, radius_px)
	return fallback


static func make_swept_weapon(
	p_id: String = "weapon_main",
	p_start_sock: String = "item_root",
	p_end_sock: String = "item_tip",
	p_radius: float = 6.5,
	p_window_id: String = "hitbox_main"
) -> PFHitboxDefinition:
	var h := PFHitboxDefinition.new()
	h.hitbox_id = p_id
	h.activation_window_id = p_window_id
	h.shape_type = ShapeType.CAPSULE
	h.attachment_mode = AttachmentMode.SWEPT_SOCKET_PAIR
	h.socket_start_name = p_start_sock
	h.socket_end_name = p_end_sock
	h.radius_px = p_radius
	h.enable_swept_detection = true
	return h


static func make_local_box(
	p_id: String,
	p_offset: Vector2,
	p_size: Vector2,
	p_window_id: String = "hitbox_main"
) -> PFHitboxDefinition:
	var h := PFHitboxDefinition.new()
	h.hitbox_id = p_id
	h.activation_window_id = p_window_id
	h.shape_type = ShapeType.RECTANGLE
	h.attachment_mode = AttachmentMode.ATTACHED_LOCAL
	h.local_offset = p_offset
	h.rect_size_px = p_size
	h.enable_swept_detection = false
	return h
