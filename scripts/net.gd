extends Node
# Bytes between phones on one Wi-Fi or hotspot: a host with up to 7 guests, and finding hosts nearby. Knows nothing of the race.

signal came(peer: int)   # on a guest: 1, once connected to the host
signal gone(peer: int)
signal got(peer: int, data: PackedByteArray)

const PORT := 24550
const FIND_PORT := 24551
const ASK := "JUNOON?"
const MAX_PACKET := 2048
const FIND_EVERY := 16   # ms between questions: a whole network in 4 s
const MOVED := 3000      # ms of silence before a room's other address is taken
const FORGET := 5000     # ms after a room's last answer

var about := Callable()  # host: () -> Array describing the room, sent to phones that look for one
var found := {}          # room code -> [address, heard at ms, that array]
var _peer: ENetMultiplayerPeer
var _udp: PacketPeerUDP  # host: answers; guest: asks
var _hosting := false
var _asked := 0
var _nets: Array[String] = []
var _next := 0
var _patience := 60000
var _last := 0           # our clock at the last frame
var _heard := {}         # peer -> our clock at its last packet

func host(guests: int) -> bool:
	_peer = ENetMultiplayerPeer.new()
	if _peer.create_server(PORT, guests) != OK:
		_peer = null
		return false
	_hosting = true
	_udp = PacketPeerUDP.new()
	if _udp.bind(FIND_PORT) != OK: # guests cannot find us, so do not pretend to host
		close()
		return false
	_listen()
	return true

func join(address: String, port := PORT) -> bool:
	look(false)
	_peer = ENetMultiplayerPeer.new()
	if _peer.create_client(address, port) != OK:
		_peer = null
		return false
	_listen()
	return true

func _listen() -> void:
	_peer.peer_connected.connect(func(id: int):
		_heard[id] = Time.get_ticks_msec()
		_peer.get_peer(id).set_timeout(0, 120000, 120000) # ENet looks only when it resends, ever more rarely; we count ourselves
		came.emit(id))
	_peer.peer_disconnected.connect(func(id: int):
		if _heard.erase(id):
			gone.emit(id))

func close() -> void:
	if _peer:
		flush()
		_heard.clear() # so that our own goodbye is not taken for a loss
		_peer.close()
		_peer = null
	_heard.clear()
	look(false)
	_hosting = false

func send(peer: int, data: PackedByteArray, reliable := true) -> void:
	if _peer == null or _peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED or (_hosting and _peer.get_peer(peer) == null):
		return
	_peer.set_target_peer(peer)
	_peer.transfer_mode = MultiplayerPeer.TRANSFER_MODE_RELIABLE if reliable else MultiplayerPeer.TRANSFER_MODE_UNRELIABLE
	_peer.put_packet(data)

func flush() -> void: # out with what was said, now and not at the next frame
	if _peer and _peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		_peer.host.flush()

func kick(peer: int) -> void: # after what was already sent to it
	if _peer and _peer.get_peer(peer):
		_peer.get_peer(peer).peer_disconnect_later()

func patience(ms: int) -> void: # silence before a phone counts as gone; the room keeps everyone talking
	if ms == _patience:
		return
	_patience = ms
	_all_heard()

func _all_heard() -> void:
	for id in _heard:
		_heard[id] = Time.get_ticks_msec()

func _check_silence() -> void:
	for id in _heard.keys():
		if Time.get_ticks_msec() - _heard[id] > _patience:
			_heard.erase(id)
			if _hosting:
				_peer.disconnect_peer(id, true)
			else:
				_peer.close()
				_peer = null
			gone.emit(id)

func look(on: bool) -> void:
	if _udp:
		_udp.close()
		_udp = null
	found.clear()
	if on:
		_udp = PacketPeerUDP.new()
		_udp.bind(0)
		_udp.set_broadcast_enabled(true)
		_next = 0

func _process(_delta: float) -> void:
	var stood := Time.get_ticks_msec() - _last > 1000
	_last = Time.get_ticks_msec()
	if _peer:
		_peer.poll()
		while _peer and _peer.get_available_packet_count() > 0:
			var from := _peer.get_packet_peer()
			var data := _peer.get_packet()
			if _heard.has(from):
				_heard[from] = Time.get_ticks_msec()
			if data.size() <= MAX_PACKET:
				got.emit(from, data)
		if _peer and _peer.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
			_peer = null
			_heard.clear()
			gone.emit(1)
		if stood: # it was us who stood still (loading, or the app in the background)
			_all_heard()
		_check_silence()
	if _udp == null:
		return
	var now := Time.get_ticks_msec()
	if not _hosting and now - _asked >= FIND_EVERY:
		_asked = now
		_ask()
	while _udp and _udp.get_available_packet_count() > 0:
		var data := _udp.get_packet()
		if _hosting:
			if data.get_string_from_ascii() == ASK and _udp.get_packet_ip() != "":
				_udp.set_dest_address(_udp.get_packet_ip(), _udp.get_packet_port())
				_udp.put_packet(var_to_bytes(about.call()))
		elif data.size() <= 256:
			var a = bytes_to_var(data)
			if a is Array and a.size() == 5 and a[0] is String and a[1] is int and a[2] is String and a[3] is int and a[4] is bool:
				var code: String = a[0].left(5)
				var ip := _udp.get_packet_ip()
				# A host can answer from two addresses: stay with the first while it answers, or the list flips between them.
				if not found.has(code) or found[code][0] == ip or now - found[code][1] > MOVED:
					found[code] = [ip, now, a]
	for code in found.keys():
		if now - found[code][1] > FORGET:
			found.erase(code)

# Asks the addresses of our own network one by one, a single one each time: a burst fills the socket and freezes the game for
# seconds. The broadcast is quicker where it works, but phones often drop it.
# shortcut: only the 254 addresses that share our first three numbers; needs the netmask on a larger network.
func _ask() -> void:
	if _nets.is_empty() or _next % (254 * _nets.size()) == 0: # also notices a Wi-Fi joined meanwhile
		_nets.clear()
		_next = 0
		for ip in IP.get_local_addresses():
			if ip.begins_with("192.168.") or ip.begins_with("10.") or (ip.begins_with("172.") and int(ip.get_slice(".", 1)) in range(16, 32)):
				_nets.append(ip.left(ip.rfind(".") + 1))
	if _next % 60 == 0:
		_question("127.0.0.1")
		for code in found:
			_question(found[code][0])
		for n in _nets:
			_question(n + "255")
	if not _nets.is_empty():
		_question(_nets[_next % _nets.size()] + str(1 + _next / _nets.size()))
	_next += 1

func _question(address: String) -> void:
	_udp.set_dest_address(address, FIND_PORT)
	_udp.put_packet(ASK.to_ascii_buffer())
