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


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func host(port := DEFAULT_PORT) -> Error:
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
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	online = false
	is_host = false
	local_color = PV.WHITE
	connected = false
	connection_id = ""
	connection_changed.emit()


func can_start() -> bool:
	return online and is_host and connected


func start_match(rule_data: Dictionary) -> bool:
	if not can_start():
		return false
	rpc("_client_start_match", rule_data)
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
	if int(action.get("color", -1)) != PV.BLACK:
		return
	action_requested.emit(action)


@rpc("authority", "call_remote", "reliable")
func _client_apply_action(action: Dictionary) -> void:
	action_received.emit(action)


@rpc("authority", "call_remote", "reliable")
func _client_start_match(rule_data: Dictionary) -> void:
	if is_host or not online:
		return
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
