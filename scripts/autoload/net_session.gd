extends Node
## Direct two-player ENet session. The host is authoritative; clients submit actions and
## receive the accepted action stream. A connection ID is an address and UDP port.

signal connection_changed
signal action_requested(action: Dictionary)
signal action_received(action: Dictionary)

const DEFAULT_PORT := 24567
const MAX_CLIENTS := 1

var online := false
var is_host := false
var local_color := PV.WHITE
var connected := false
var connection_id := ""
var last_error := ""
var _rtc_peer: WebRTCPeerConnection
var _rtc_candidates: Array[Dictionary] = []
var _rtc_description_type := ""
var _rtc_description_sdp := ""


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func host(port := DEFAULT_PORT) -> Error:
	if OS.has_feature("web"):
		return host_webrtc()
	stop()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_CLIENTS)
	if err != OK:
		last_error = error_string(err)
		return err
	multiplayer.multiplayer_peer = peer
	online = true
	is_host = true
	local_color = PV.WHITE
	connected = false
	connection_id = _local_connection_id(port)
	last_error = ""
	connection_changed.emit()
	return OK


func join(id: String) -> Error:
	if OS.has_feature("web"):
		return apply_webrtc_signal(id)
	stop()
	var split := id.strip_edges().rsplit(":", true, 1)
	if split.size() != 2 or not split[1].is_valid_int():
		last_error = "Enter an address in the form IP:port."
		return ERR_INVALID_PARAMETER
	var address := split[0]
	var port := int(split[1])
	if address.is_empty() or port < 1 or port > 65535:
		last_error = "That address or port is invalid."
		return ERR_INVALID_PARAMETER
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address, port)
	if err != OK:
		last_error = error_string(err)
		return err
	multiplayer.multiplayer_peer = peer
	online = true
	is_host = false
	local_color = PV.BLACK
	connected = false
	connection_id = id.strip_edges()
	last_error = ""
	connection_changed.emit()
	return OK


func stop() -> void:
	if _rtc_peer != null:
		_rtc_peer.close()
		_rtc_peer = null
	_rtc_candidates.clear()
	_rtc_description_type = ""
	_rtc_description_sdp = ""
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	online = false
	is_host = false
	local_color = PV.WHITE
	connected = false
	connection_id = ""
	connection_changed.emit()


## Browser matches use manual SDP exchange as signaling. This avoids requiring a
## separate signaling server; ICE/STUN still negotiates the peer-to-peer path.
func host_webrtc() -> Error:
	stop()
	var peer := WebRTCMultiplayerPeer.new()
	var err := peer.create_server()
	if err != OK:
		last_error = error_string(err)
		return err
	_rtc_peer = WebRTCPeerConnection.new()
	err = _rtc_peer.initialize({"iceServers": [{"urls": ["stun:stun.l.google.com:19302"]}]})
	if err != OK:
		last_error = error_string(err)
		return err
	_rtc_peer.ice_candidate_created.connect(_on_rtc_ice_candidate)
	_rtc_peer.session_description_created.connect(_on_rtc_description_created)
	err = peer.add_peer(_rtc_peer, 2)
	if err != OK:
		last_error = error_string(err)
		return err
	multiplayer.multiplayer_peer = peer
	err = _rtc_peer.create_offer()
	if err != OK:
		last_error = error_string(err)
		return err
	online = true
	is_host = true
	local_color = PV.WHITE
	connected = false
	connection_id = "WebRTC offer pending"
	last_error = ""
	connection_changed.emit()
	return OK


func apply_webrtc_signal(signal_text: String) -> Error:
	var parsed: Variant = JSON.parse_string(signal_text.strip_edges())
	if not parsed is Dictionary:
		last_error = "Paste the other device's WebRTC signal JSON."
		return ERR_INVALID_DATA
	var data: Dictionary = parsed
	var kind := String(data.get("type", ""))
	var sdp := String(data.get("sdp", ""))
	if kind not in ["offer", "answer"] or sdp.is_empty():
		last_error = "The WebRTC signal is missing its offer or answer."
		return ERR_INVALID_DATA
	if kind == "offer":
		stop()
		var peer := WebRTCMultiplayerPeer.new()
		var err := peer.create_client(2)
		if err != OK:
			last_error = error_string(err)
			return err
		_rtc_peer = WebRTCPeerConnection.new()
		err = _rtc_peer.initialize({"iceServers": [{"urls": ["stun:stun.l.google.com:19302"]}]})
		if err != OK:
			last_error = error_string(err)
			return err
		_rtc_peer.ice_candidate_created.connect(_on_rtc_ice_candidate)
		_rtc_peer.session_description_created.connect(_on_rtc_description_created)
		err = peer.add_peer(_rtc_peer, 1)
		if err != OK:
			last_error = error_string(err)
			return err
		multiplayer.multiplayer_peer = peer
		local_color = PV.BLACK
	else:
		if not online or not is_host or _rtc_peer == null:
			last_error = "Create a WebRTC offer before applying an answer."
			return ERR_UNCONFIGURED
	local_color = PV.BLACK if kind == "offer" else PV.WHITE
	var err := _rtc_peer.set_remote_description(kind, sdp)
	if err != OK:
		last_error = error_string(err)
		return err
	for candidate_value in data.get("candidates", []):
		var candidate: Dictionary = candidate_value
		err = _rtc_peer.add_ice_candidate(String(candidate.get("media", "0")), int(candidate.get("index", 0)), String(candidate.get("name", "")))
		if err != OK:
			last_error = error_string(err)
			return err
	if kind == "offer":
		online = true
		is_host = false
		connected = false
		connection_id = "WebRTC answer pending"
		last_error = ""
		connection_changed.emit()
	return OK


func get_webrtc_signal() -> String:
	if _rtc_peer == null or _rtc_description_sdp.is_empty() or _rtc_peer.get_gathering_state() != WebRTCPeerConnection.GATHERING_STATE_COMPLETE:
		return ""
	return JSON.stringify({"type": _rtc_description_type, "sdp": _rtc_description_sdp, "candidates": _rtc_candidates})


func _on_rtc_description_created(kind: String, sdp: String) -> void:
	_rtc_description_type = kind
	_rtc_description_sdp = sdp
	_rtc_peer.set_local_description(kind, sdp)


func _on_rtc_ice_candidate(media: String, index: int, name: String) -> void:
	_rtc_candidates.append({"media": media, "index": index, "name": name})


func _process(_delta: float) -> void:
	if _rtc_peer != null:
		_rtc_peer.poll()
		if not is_host and multiplayer.multiplayer_peer is WebRTCMultiplayerPeer and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED and not connected:
			connected = true
			connection_changed.emit()


func can_start() -> bool:
	return online and is_host and connected


func start_match(rule_data: Dictionary, host_color_choice: int = -1) -> bool:
	if not can_start():
		return false
	local_color = randi_range(PV.WHITE, PV.BLACK) if host_color_choice < PV.WHITE or host_color_choice > PV.BLACK else host_color_choice
	rpc("_client_start_match", rule_data, local_color)
	App.rules = PVRules.from_dict(rule_data)
	App.goto(App.GAME)
	return true


func request_action(action: Dictionary) -> void:
	if not online:
		return
	if int(action.get("color", -1)) != local_color:
		return
	if is_host:
		action_requested.emit(action)
	else:
		rpc_id(1, "_server_submit_action", action)


func broadcast_action(action: Dictionary) -> void:
	if online and is_host and connected:
		rpc("_client_apply_action", action)


@rpc("any_peer", "call_remote", "reliable")
func _server_submit_action(action: Dictionary) -> void:
	if not online or not is_host or multiplayer.get_remote_sender_id() != 2:
		return
	if int(action.get("color", -1)) != 1 - local_color:
		return
	action_requested.emit(action)


@rpc("authority", "call_remote", "reliable")
func _client_apply_action(action: Dictionary) -> void:
	action_received.emit(action)


@rpc("authority", "call_remote", "reliable")
func _client_start_match(rule_data: Dictionary, host_color: int) -> void:
	if is_host or not online:
		return
	local_color = PV.BLACK if host_color == PV.WHITE else PV.WHITE
	App.rules = PVRules.from_dict(rule_data)
	App.goto(App.GAME)


func _on_peer_connected(id: int) -> void:
	if is_host and id == 2:
		connected = true
		connection_changed.emit()


func _on_peer_disconnected(id: int) -> void:
	if is_host and id == 2:
		connected = false
		last_error = "The other player disconnected."
		connection_changed.emit()


func _on_connected_to_server() -> void:
	connected = true
	last_error = ""
	connection_changed.emit()


func _on_connection_failed() -> void:
	connected = false
	last_error = "Connection failed. Check the address, port forwarding, and firewall."
	connection_changed.emit()


func _on_server_disconnected() -> void:
	connected = false
	last_error = "The host disconnected."
	connection_changed.emit()


func _local_connection_id(port: int) -> String:
	for address in IP.get_local_addresses():
		var a := String(address)
		if a.contains(":") or a.begins_with("127.") or a.begins_with("169.254."):
			continue
		return "%s:%d" % [a, port]
	return "127.0.0.1:%d" % port
