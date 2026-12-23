extends SceneTree
# A bad network between one guest and the host: port 24560 -> 24550, 100 +-10 ms each way, 5 % lost, and nothing at
# all for 6.5 s after the word DARK.  Used by net_test.sh.

var guest := PacketPeerUDP.new()
var host := PacketPeerUDP.new()
var dark := 0
var wire: Array = [] # [due ms, to host, bytes]

func _initialize() -> void:
	guest.bind(24560, "127.0.0.1")
	host.connect_to_host("127.0.0.1", 24550)

func _process(_delta: float) -> bool:
	var now := Time.get_ticks_msec()
	for side: PacketPeerUDP in [guest, host]:
		while side.get_available_packet_count() > 0:
			var data := side.get_packet()
			if data == "DARK".to_ascii_buffer():
				dark = now + 6500
				continue
			if side == guest:
				guest.set_dest_address(guest.get_packet_ip(), guest.get_packet_port())
			if randf() > 0.05 and now > dark:
				wire.append([now + 100 + randi_range(-10, 10), side == guest, data])
	for w in wire.duplicate():
		if w[0] <= now:
			(host if w[1] else guest).put_packet(w[2])
			wire.erase(w)
	OS.delay_msec(1)
	return false
