@tool
class_name PFStudioSubElementProxies
extends RefCounted
## Агрегатор прокси-адаптеров подэлементов для штатного Godot Inspector (§16).
## Каждый прокси вынесен в отдельный `.gd` скрипт с глобальным `class_name`, чтобы Godot 4.7
## Inspector нативно отображал их свойства и иконки без ошибок отсутствия пути скрипта.

const AnimEventProxy := preload("res://addons/pixel_forge_studio/integration/inspector/proxies/pf_studio_anim_event_proxy.gd")
const PoseKeyframeProxy := preload("res://addons/pixel_forge_studio/integration/inspector/proxies/pf_studio_pose_keyframe_proxy.gd")
const ComboNodeProxy := preload("res://addons/pixel_forge_studio/integration/inspector/proxies/pf_studio_combo_node_proxy.gd")
const ComboTransitionProxy := preload("res://addons/pixel_forge_studio/integration/inspector/proxies/pf_studio_combo_transition_proxy.gd")
const AbilityTaskStepProxy := preload("res://addons/pixel_forge_studio/integration/inspector/proxies/pf_studio_ability_task_step_proxy.gd")
