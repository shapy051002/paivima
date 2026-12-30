extends Node
## Direct two-player session. Desktop uses ENet (host IP:port). Web uses WebRTC with a
## one-code handshake: the host creates a short match code, the guest enters it, and the
## SDP offer/answer + ICE candidates are exchanged automatically over a public MQTT-over-
## WebSocket broker (EMQX). Game traffic itself stays peer-to-peer over WebRTC.

signal connection_changed
signal action_requested(action: Dictionary)
signal action_received(action: Dictionary)

const DEFAULT_PORT := 24567
const MAX_CLIENTS := 1

# ---- web one-code signaling (MQTT 3.1.1 over WebSocket)
const MQTT_URL := "wss://broker.emqx.io:8084/mqtt"
const MQTT_SUBPROTOCOL := "mqtt"
const TOPIC_PREFIX := "paivima/v1/"
const CODE_ALPHABET := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
const CODE_LEN := 6
const RELAY_VERSION := 1
const MAX_SIGNAL_BYTES := 1 << 20
const PUBLISH_FALLBACK_SEC := 8.0
const SIGNAL_REPUBLISH_MS := 2500
const MQTT_CONNECT_TIMEOUT_MS := 10000
const MQTT_ACK_TIMEOUT_MS := 8000
const MQTT_KEEPALIVE_SEC := 20.0
const MQTT_RETRY_SEC := 2.0

enum MqttState { IDLE, CONNECTING, WAIT_CONNACK, WAIT_SUBACK, READY }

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

var _relay_active := false
var _relay_topic := ""
var _relay_sid := ""
var _received_offer := false
var _answer_applied := false
var _publish_wait := 0.0
var _signal_last_pub_ms := 0
var _signal_fail_reported := false
var _mqtt: WebSocketPeer
var _mqtt_state: int = MqttState.IDLE
var _mqtt_deadline_ms := 0
var _mqtt_retry_wait := 0.0
var _mqtt_ping_wait := 0.0
var _mqtt_fail_events := 0
var _mqtt_packet_id := 0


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
		return join_webrtc(id)
	stop()
	var split := id.strip_edges().rsplit(":", true, 1)
	if split.size() != 2 or not split[1].is_valid_int():
		last_error = Loc.t("MULTI_ERR_ADDRESS")
		return ERR_INVALID_PARAMETER
	var address := split[0]
	var port := int(split[1])
	if address.is_empty() or port < 1 or port > 65535:
		last_error = Loc.t("MULTI_ERR_ADDRESS_INVALID")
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
	_relay_active = false
	_reset_relay()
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


# ============================================================ web one-code WebRTC
## Host creates a short match code, an offer, and publishes the offer under that code's
## relay topic. The guest enters the code, downloads the offer, publishes an answer, and
## both sides connect automatically.
func host_webrtc() -> Error:
	stop()
	var code := _random_code()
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
	connection_id = code
	last_error = ""
	_start_relay(code)
	connection_changed.emit()
	return OK


func join_webrtc(code_text: String) -> Error:
	var code := _normalize_code(code_text)
	if code == "":
		last_error = Loc.t("MULTI_ERR_CODE")
		return ERR_INVALID_PARAMETER
	stop()
	online = true
	is_host = false
	local_color = PV.BLACK
	connected = false
	connection_id = code
	last_error = ""
	_start_relay(code)
	connection_changed.emit()
	return OK


func _random_code() -> String:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var out := ""
	for i in CODE_LEN:
		out += CODE_ALPHABET[rng.randi_range(0, CODE_ALPHABET.length() - 1)]
	return out


func _normalize_code(text: String) -> String:
	var s := text.strip_edges().to_upper()
	if s.begins_with("PAIVIMA-V1-"):
		s = s.substr(11)
	var out := ""
	for ch in s:
		if ch == "-" or ch == " " or ch == "\t" or ch == "\n" or ch == "\r":
			continue
		out += ch
	if out.length() != CODE_LEN:
		return ""
	for ch in out:
		if not CODE_ALPHABET.contains(ch):
			return ""
	return out


func _start_relay(code: String) -> void:
	_reset_relay()
	_relay_active = true
	_relay_topic = TOPIC_PREFIX + code.to_lower()
	_relay_sid = _random_code().to_lower() + str(Time.get_ticks_msec())
	_publish_wait = 0.0
	_signal_last_pub_ms = 0
	_mqtt_retry_wait = 0.0
	_open_mqtt_socket()


func _reset_relay() -> void:
	_relay_topic = ""
	_relay_sid = ""
	_received_offer = false
	_answer_applied = false
	_publish_wait = 0.0
	_signal_last_pub_ms = 0
	_signal_fail_reported = false
	_mqtt_shutdown()
	_mqtt_fail_events = 0
	_mqtt_retry_wait = 0.0


func _fail_signal() -> void:
	last_error = Loc.t("MULTI_ERR_SIGNAL")
	_signal_fail_reported = true
	stop()


func _report_relay_error() -> void:
	if _signal_fail_reported:
		return
	_signal_fail_reported = true
	last_error = Loc.t("MULTI_ERR_RELAY")
	connection_changed.emit()


func _on_transport_connected() -> void:
	if connected:
		return
	connected = true
	last_error = ""
	_relay_active = false
	_mqtt_shutdown()
	connection_changed.emit()


func _process(delta: float) -> void:
	if _rtc_peer != null:
		_rtc_peer.poll()
	if multiplayer.multiplayer_peer is WebRTCMultiplayerPeer and not connected:
		var mp := multiplayer.multiplayer_peer as WebRTCMultiplayerPeer
		if is_host:
			# A WebRTC server is "connected" as soon as it is ready; wait for the one peer.
			if mp.has_peer(2):
				var info: Variant = mp.get_peer(2)
				if info is Dictionary and bool((info as Dictionary).get("connected", false)):
					_on_transport_connected()
		elif mp.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
			_on_transport_connected()
	if _relay_active:
		_poll_mqtt(delta)
		_maybe_publish_local_signal(delta)


# ---- minimal MQTT 3.1.1 client (QoS 0) over WebSocket for signaling only
func _open_mqtt_socket() -> void:
	if _mqtt != null:
		return
	var ws := WebSocketPeer.new()
	ws.supported_protocols = PackedStringArray([MQTT_SUBPROTOCOL])
	ws.inbound_buffer_size = 1 << 20
	var err := ws.connect_to_url(MQTT_URL)
	if err != OK:
		_mqtt_connection_lost()
		return
	_mqtt = ws
	_mqtt_state = MqttState.CONNECTING
	_mqtt_deadline_ms = Time.get_ticks_msec() + MQTT_CONNECT_TIMEOUT_MS


func _mqtt_shutdown() -> void:
	if _mqtt != null:
		if _mqtt.get_ready_state() == WebSocketPeer.STATE_OPEN:
			_mqtt.send(PackedByteArray([0xE0, 0]), WebSocketPeer.WRITE_MODE_BINARY)
		_mqtt.close()
		_mqtt = null
	_mqtt_state = MqttState.IDLE
	_mqtt_ping_wait = 0.0
	_mqtt_packet_id = 0


func _mqtt_connection_lost() -> void:
	if _mqtt != null:
		_mqtt.close()
		_mqtt = null
	_mqtt_state = MqttState.IDLE
	_mqtt_ping_wait = 0.0
	_signal_last_pub_ms = 0
	if not _relay_active:
		return
	_mqtt_fail_events += 1
	if _mqtt_fail_events >= 3:
		_report_relay_error()
	_mqtt_retry_wait = MQTT_RETRY_SEC


func _poll_mqtt(delta: float) -> void:
	if _mqtt_state == MqttState.IDLE:
		_mqtt_retry_wait -= delta
		if _mqtt_retry_wait <= 0.0:
			_open_mqtt_socket()
		return
	if _mqtt == null:
		_mqtt_state = MqttState.IDLE
		return
	_mqtt.poll()
	var now := Time.get_ticks_msec()
	var ws_state := _mqtt.get_ready_state()
	if ws_state == WebSocketPeer.STATE_CONNECTING:
		if now > _mqtt_deadline_ms:
			_mqtt_connection_lost()
		return
	if ws_state == WebSocketPeer.STATE_CLOSING or ws_state == WebSocketPeer.STATE_CLOSED:
		_mqtt_connection_lost()
		return
	if ws_state != WebSocketPeer.STATE_OPEN:
		return
	if _mqtt_state == MqttState.CONNECTING:
		if not _mqtt_send(_mqtt_connect_packet()):
			_mqtt_connection_lost()
			return
		_mqtt_state = MqttState.WAIT_CONNACK
		_mqtt_deadline_ms = now + MQTT_ACK_TIMEOUT_MS
	elif _mqtt_state != MqttState.READY and now > _mqtt_deadline_ms:
		_mqtt_connection_lost()
		return
	while _mqtt != null and _mqtt.get_available_packet_count() > 0:
		var pkt := _mqtt.get_packet()
		_handle_mqtt_packet(pkt)
		if _mqtt_state == MqttState.IDLE or _mqtt == null:
			return
	if _mqtt_state == MqttState.READY:
		_mqtt_ping_wait += delta
		if _mqtt_ping_wait >= MQTT_KEEPALIVE_SEC:
			_mqtt_ping_wait = 0.0
			_mqtt_send(PackedByteArray([0xC0, 0]))


func _handle_mqtt_packet(pkt: PackedByteArray) -> void:
	if pkt.is_empty():
		return
	var kind := pkt[0] >> 4
	match kind:
		2: # CONNACK
			if _mqtt_state == MqttState.WAIT_CONNACK and pkt.size() >= 4 and pkt[3] == 0:
				_send_mqtt_subscribe()
				_mqtt_state = MqttState.WAIT_SUBACK
				_mqtt_deadline_ms = Time.get_ticks_msec() + MQTT_ACK_TIMEOUT_MS
			else:
				_mqtt_connection_lost()
		9: # SUBACK
			if _mqtt_state == MqttState.WAIT_SUBACK and pkt.size() >= 5:
				_mqtt_state = MqttState.READY
				_mqtt_fail_events = 0
				_mqtt_ping_wait = 0.0
				_signal_last_pub_ms = 0
				if last_error == Loc.t("MULTI_ERR_RELAY"):
					last_error = ""
					connection_changed.emit()
		3: # PUBLISH
			_handle_mqtt_publish(pkt)


func _handle_mqtt_publish(pkt: PackedByteArray) -> void:
	if pkt.size() < 4:
		return
	var qos := (pkt[0] >> 1) & 0x03
	var pos := 1
	var mult := 1
	var rem := 0
	while pos < pkt.size():
		var b := pkt[pos]
		pos += 1
		rem += (b & 0x7F) * mult
		if (b & 0x80) == 0:
			break
		mult *= 128
		if mult > 128 * 128 * 128:
			return
	if pos + 2 > pkt.size():
		return
	var tlen := (pkt[pos] << 8) | pkt[pos + 1]
	pos += 2
	if pos + tlen > pkt.size():
		return
	var topic := pkt.slice(pos, pos + tlen).get_string_from_utf8()
	pos += tlen
	if qos > 0:
		pos += 2
	if pos >= pkt.size() or topic != _relay_topic:
		return
	var payload := pkt.slice(pos).get_string_from_utf8()
	_consume_relay_message(payload)


func _mqtt_send(bytes: PackedByteArray) -> bool:
	if _mqtt == null or _mqtt.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return false
	return _mqtt.send(bytes, WebSocketPeer.WRITE_MODE_BINARY) == OK


func _mqtt_len_bytes(n: int) -> PackedByteArray:
	var out := PackedByteArray()
	while true:
		var b := n % 128
		n = n / 128
		if n > 0:
			b |= 0x80
		out.append(b)
		if n == 0:
			break
	return out


func _mqtt_str(s: String) -> PackedByteArray:
	var b := s.to_utf8_buffer()
	var out := PackedByteArray()
	out.append((b.size() >> 8) & 0xFF)
	out.append(b.size() & 0xFF)
	out.append_array(b)
	return out


func _mqtt_packet(header: int, body: PackedByteArray) -> PackedByteArray:
	var out := PackedByteArray([header])
	out.append_array(_mqtt_len_bytes(body.size()))
	out.append_array(body)
	return out


func _mqtt_connect_packet() -> PackedByteArray:
	var client_id := "paivima-%s-%d" % [_random_code().to_lower(), randi() % 100000]
	var body := _mqtt_str("MQTT")
	body.append(4) # protocol level 3.1.1
	body.append(0x02) # clean session
	body.append((int(MQTT_KEEPALIVE_SEC) >> 8) & 0xFF)
	body.append(int(MQTT_KEEPALIVE_SEC) & 0xFF)
	body.append_array(_mqtt_str(client_id))
	return _mqtt_packet(0x10, body)


func _send_mqtt_subscribe() -> void:
	_mqtt_packet_id = (_mqtt_packet_id % 65535) + 1
	var body := PackedByteArray([(_mqtt_packet_id >> 8) & 0xFF, _mqtt_packet_id & 0xFF])
	body.append_array(_mqtt_str(_relay_topic))
	body.append(0) # QoS 0
	_mqtt_send(_mqtt_packet(0x82, body))


func _mqtt_publish(text: String) -> void:
	if _mqtt_state != MqttState.READY:
		return
	var body := _mqtt_str(_relay_topic)
	body.append_array(text.to_utf8_buffer())
	_mqtt_send(_mqtt_packet(0x30, body))


func _maybe_publish_local_signal(delta: float) -> void:
	if _rtc_peer == null or _mqtt_state != MqttState.READY or _relay_topic == "":
		return
	if _rtc_description_sdp == "":
		return
	var publish_kind := ""
	if is_host and _rtc_description_type == "offer":
		publish_kind = "offer"
	elif not is_host and _received_offer and _rtc_description_type == "answer":
		publish_kind = "answer"
	if publish_kind == "":
		return
	var now := Time.get_ticks_msec()
	if _signal_last_pub_ms > 0:
		# Re-send until the peer connects: QoS 0 messages are not retained.
		if now - _signal_last_pub_ms < SIGNAL_REPUBLISH_MS:
			return
	else:
		_publish_wait += delta
		var done := _rtc_peer.get_gathering_state() == WebRTCPeerConnection.GATHERING_STATE_COMPLETE
		if not done and _publish_wait < PUBLISH_FALLBACK_SEC:
			return
	_signal_last_pub_ms = now
	var inner := {
		"type": publish_kind,
		"sdp": _rtc_description_sdp,
		"candidates": _rtc_candidates,
	}
	var raw := JSON.stringify(inner).to_utf8_buffer()
	var comp := raw.compress(FileAccess.COMPRESSION_GZIP)
	var z := 1
	if comp.is_empty():
		comp = raw
		z = 0
	var env := {
		"v": RELAY_VERSION, "k": publish_kind, "s": _relay_sid,
		"z": z, "d": Marshalls.raw_to_base64(comp),
	}
	_mqtt_publish(JSON.stringify(env))


func _consume_relay_message(msg_text: String) -> void:
	var parsed: Variant = JSON.parse_string(msg_text)
	if not (parsed is Dictionary):
		return
	var env: Dictionary = parsed
	if int(env.get("v", 0)) != RELAY_VERSION:
		return
	var kind := String(env.get("k", ""))
	var sid := String(env.get("s", ""))
	if kind not in ["offer", "answer"] or sid == "":
		return
	if kind == "answer" and (not is_host or sid != _relay_sid):
		return
	var z := int(env.get("z", 1))
	var d := String(env.get("d", ""))
	var inner: Variant = _decode_chunk(d, z)
	if not (inner is Dictionary):
		return
	var data: Dictionary = inner
	if String(data.get("type", "")) != kind:
		return
	var sdp := String(data.get("sdp", ""))
	if sdp == "":
		return
	if kind == "offer":
		if is_host or _received_offer:
			return
		_received_offer = true
		_relay_sid = sid
		_accept_offer(data)
	else:
		if not is_host or _answer_applied:
			return
		_apply_answer(data)


func _decode_chunk(d: String, z: int) -> Variant:
	var bytes: PackedByteArray
	if z == 1:
		var comp := Marshalls.base64_to_raw(d)
		if comp.is_empty():
			return null
		bytes = comp.decompress_dynamic(MAX_SIGNAL_BYTES, FileAccess.COMPRESSION_GZIP)
	else:
		bytes = Marshalls.base64_to_raw(d)
	if bytes.is_empty():
		return null
	return JSON.parse_string(bytes.get_string_from_utf8())


func _accept_offer(data: Dictionary) -> void:
	var peer := WebRTCMultiplayerPeer.new()
	var err := peer.create_client(2)
	if err != OK:
		_fail_signal()
		return
	_rtc_peer = WebRTCPeerConnection.new()
	err = _rtc_peer.initialize({"iceServers": [{"urls": ["stun:stun.l.google.com:19302"]}]})
	if err != OK:
		_fail_signal()
		return
	_rtc_peer.ice_candidate_created.connect(_on_rtc_ice_candidate)
	_rtc_peer.session_description_created.connect(_on_rtc_description_created)
	err = peer.add_peer(_rtc_peer, 1)
	if err != OK:
		_fail_signal()
		return
	multiplayer.multiplayer_peer = peer
	local_color = PV.BLACK
	err = _rtc_peer.set_remote_description("offer", String(data.get("sdp", "")))
	if err != OK:
		_fail_signal()
		return
	if not _add_remote_candidates(data):
		_fail_signal()
		return


func _apply_answer(data: Dictionary) -> void:
	if _rtc_peer == null:
		return
	var err := _rtc_peer.set_remote_description("answer", String(data.get("sdp", "")))
	if err != OK:
		_fail_signal()
		return
	if not _add_remote_candidates(data):
		_fail_signal()
		return
	_answer_applied = true


func _add_remote_candidates(data: Dictionary) -> bool:
	if _rtc_peer == null:
		return false
	for candidate_value in data.get("candidates", []):
		if not (candidate_value is Dictionary):
			continue
		var candidate: Dictionary = candidate_value
		var err := _rtc_peer.add_ice_candidate(
			String(candidate.get("media", "0")),
			int(candidate.get("index", 0)),
			String(candidate.get("name", "")))
		if err != OK:
			return false
	return true


func _on_rtc_description_created(kind: String, sdp: String) -> void:
	_rtc_description_type = kind
	_rtc_description_sdp = sdp
	_publish_wait = 0.0
	_signal_last_pub_ms = 0
	if _rtc_peer != null:
		_rtc_peer.set_local_description(kind, sdp)


func _on_rtc_ice_candidate(media: String, index: int, name: String) -> void:
	_rtc_candidates.append({"media": media, "index": index, "name": name})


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
		_on_transport_connected()


func _on_peer_disconnected(id: int) -> void:
	if is_host and id == 2:
		connected = false
		last_error = Loc.t("MULTI_ERR_DISCONNECTED")
		connection_changed.emit()


func _on_connected_to_server() -> void:
	_on_transport_connected()


func _on_connection_failed() -> void:
	connected = false
	last_error = Loc.t("MULTI_ERR_CONNECT_FAILED")
	connection_changed.emit()


func _on_server_disconnected() -> void:
	connected = false
	last_error = Loc.t("MULTI_ERR_HOST_LEFT")
	connection_changed.emit()


func _local_connection_id(port: int) -> String:
	for address in IP.get_local_addresses():
		var a := String(address)
		if a.contains(":") or a.begins_with("127.") or a.begins_with("169.254."):
			continue
		return "%s:%d" % [a, port]
	return "127.0.0.1:%d" % port
