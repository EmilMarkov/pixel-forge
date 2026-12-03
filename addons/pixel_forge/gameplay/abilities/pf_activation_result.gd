@tool
class_name PFActivationResult
extends RefCounted
## Детальный диагностический результат проверки или попытки активации способности (Pixel Forge v5.0).

enum FailureReason {
	SUCCESS = 0,
	MISSING_ABILITY = 1,
	INSUFFICIENT_RESOURCES = 2,
	COOLDOWN_ACTIVE = 3,
	REQUIRED_TAG_MISSING = 4,
	BLOCKED_BY_TAG = 5,
	TARGET_REQUIRED_TAG_MISSING = 6,
	TARGET_BLOCKED_BY_TAG = 7,
	INVALID_TARGET = 8,
	ALREADY_ACTIVE = 9,
	BLOCKED_BY_ABILITY = 10,
	OWNER_DEAD = 11,
	ANIMATION_UNAVAILABLE = 12,
	CUSTOM_CONDITION_FAILED = 13,
	REENTRANCY_BUDGET_EXCEEDED = 14,
	ALREADY_COMMITTED = 15,
	COMMIT_IN_PROGRESS = 16,
	COMMIT_REJECTED = 17,
	INVALID_ABILITY_INSTANCE = 18,
	ABILITY_CANCELLED = 19,
	TRANSACTION_DEFERRED = 20,
	INVALID_RESOURCE_CONFIGURATION = 21,
}

const REASON_NAMES: Array[String] = [
	"SUCCESS",
	"MISSING_ABILITY",
	"INSUFFICIENT_RESOURCES",
	"COOLDOWN_ACTIVE",
	"REQUIRED_TAG_MISSING",
	"BLOCKED_BY_TAG",
	"TARGET_REQUIRED_TAG_MISSING",
	"TARGET_BLOCKED_BY_TAG",
	"INVALID_TARGET",
	"ALREADY_ACTIVE",
	"BLOCKED_BY_ABILITY",
	"OWNER_DEAD",
	"ANIMATION_UNAVAILABLE",
	"CUSTOM_CONDITION_FAILED",
	"REENTRANCY_BUDGET_EXCEEDED",
	"ALREADY_COMMITTED",
	"COMMIT_IN_PROGRESS",
	"COMMIT_REJECTED",
	"INVALID_ABILITY_INSTANCE",
	"ABILITY_CANCELLED",
	"TRANSACTION_DEFERRED",
	"INVALID_RESOURCE_CONFIGURATION",
]

var success: bool = false
var activation_id: int = 0
var ability_id: String = ""
var failure_reason: FailureReason = FailureReason.SUCCESS
var missing_tags: PackedStringArray = PackedStringArray()
var blocking_tags: PackedStringArray = PackedStringArray()
var missing_attributes: Dictionary = {}
var cooldown_remaining: float = 0.0
var cooldown_tags: PackedStringArray = PackedStringArray()
var message: String = ""


func get_reason_name() -> String:
	return REASON_NAMES[clampi(int(failure_reason), 0, REASON_NAMES.size() - 1)]


func to_dict() -> Dictionary:
	return {
		"success": success,
		"activation_id": activation_id,
		"ability_id": ability_id,
		"failure_reason": int(failure_reason),
		"failure_reason_name": get_reason_name(),
		"missing_tags": missing_tags,
		"blocking_tags": blocking_tags,
		"missing_attributes": missing_attributes.duplicate(true),
		"cooldown_remaining": cooldown_remaining,
		"cooldown_tags": cooldown_tags,
		"message": message,
	}


static func ok(p_ability_id: String, p_activation_id: int = 0) -> PFActivationResult:
	var r := PFActivationResult.new()
	r.success = true
	r.ability_id = p_ability_id
	r.activation_id = p_activation_id
	r.failure_reason = FailureReason.SUCCESS
	r.message = "OK"
	return r


static func fail(p_ability_id: String, p_reason: FailureReason, p_msg: String = "") -> PFActivationResult:
	var r := PFActivationResult.new()
	r.success = false
	r.ability_id = p_ability_id
	r.failure_reason = p_reason
	r.message = p_msg if p_msg != "" else REASON_NAMES[clampi(int(p_reason), 0, REASON_NAMES.size() - 1)]
	return r
