extends RefCounted
## Simulated Windows command prompt for network tickets: the tech is on the phone and the user types
## what they're told. run(line, net) returns what cmd.exe would print for one command on that PC.
## `net` comes from tickets.gd _make_network: fault ("dns" | "wan" | "dhcp"), ip, gw, dc, dns_name,
## domain, host, isp_hop, ms, lease_ip. After the fix step the fault becomes "ok" (healed), or "renew" for
## DHCP: the server is fixed but this PC keeps its 169.254 address until ipconfig /renew (run() then
## updates `net` to "ok" with the new lease). Supports ipconfig (/all /renew /flushdns /release), ping, nslookup <name> [server], tracert.
##
## Evidence (Day 26): every command also notes what its output showed in net.seen, so the ticket can
## tell a tested diagnosis or fix from a guess (check()). While broken: "apipa" (ipconfig shows a
## 169.254 address), "name_fail" (an outside name didn't resolve through DC01), "ip_ok" (an outside
## address answered, so the link is up), "ip_dead" (outside addresses time out past the gateway).
## Once fixed ("ok"): "lease" (ipconfig /renew got a lease), "names" (DC01 resolved an outside name),
## "outside" (an outside address answered).

const NOT_FOUND := "'%s' is not recognized as an internal or external command,\noperable program or batch file."


## Flags that take a value (ping -n 2, tracert -h 10); the value isn't the target.
const VALUE_FLAGS := ["n", "l", "w", "i", "h", "j", "k", "s", "r"]

## What a ticket says when the test behind a tag was never run (see check()).
const MISSING := {
	"apipa": "No test showed the PC's 169.254 address: ipconfig is the one that shows it",
	"name_fail": "No test showed outside names failing through DC01: nslookup google.com is the one",
	"ip_ok": "No test showed outside addresses still answering (ping 1.1.1.1), and that's what rules out the internet link",
	"ip_dead": "No test showed outside addresses timing out past the gateway: ping 1.1.1.1 or tracert 1.1.1.1 is the one",
	"lease": "Not proven: the PC never asked for a new lease, so it still has its 169.254 address (ipconfig /renew)",
	"names": "Not proven: nothing showed DC01 resolving an outside name again (nslookup google.com, answered by DC01)",
	"outside": "Not proven: nothing showed an outside address answering from the PC (ping 1.1.1.1)",
}


## The tags in `need` that this PC's tests never showed, as problems to show the player ([] = all shown).
static func check(net: Dictionary, need: Array) -> Array:
	var out: Array = []
	for tag in need:
		if not tag in net.get("seen", []):
			out.append(MISSING.get(tag, tag))
	return out


static func _saw(net: Dictionary, tag: String) -> void:
	if not net.has("seen"):
		net.seen = []
	if not tag in net.seen:
		net.seen.append(tag)


static func run(line: String, net: Dictionary) -> String:
	var parts := line.strip_edges().split(" ", false)
	if parts.is_empty():
		return ""
	var first := parts[0]
	if "/" in first and not first.begins_with("/"):  # cmd accepts ipconfig/all, ping/?
		parts[0] = first.get_slice("/", 0)
		parts.insert(1, first.substr(first.find("/")))
	var cmd := parts[0].to_lower().trim_suffix(".exe")
	var args: Array = []
	var switches: Array = []
	var i := 1
	while i < parts.size():
		var a: String = parts[i].to_lower()
		if a.begins_with("/") or a.begins_with("-"):
			switches.append(a.substr(1))
			if cmd != "ipconfig" and a.substr(1) in VALUE_FLAGS:
				i += 1  # skip the flag's value
		else:
			args.append(a)
		i += 1
	match cmd:
		"ipconfig":
			return _ipconfig(net, switches)
		"ping":
			return _ping(net, args) if args.size() > 0 else "Usage: ping [-t] [-n count] [-l size] target_name"
		"nslookup":
			return _nslookup(net, args) if args.size() > 0 else "(Interactive nslookup isn't available here: try nslookup <name> [server])"
		"tracert":
			return _tracert(net, args) if args.size() > 0 else "Usage: tracert [-d] [-h maximum_hops] target_name"
		"help", "?":
			return "You read commands out and the user types them. Useful here: ipconfig, ipconfig /all,\nping <ip or name>, nslookup <name> [server], tracert <ip or name>, cls"
		"exit":
			return "(Keep the user on the line until the ticket is closed.)"
		_:
			return NOT_FOUND % parts[0]


# ------------------------------------------------------------------ ipconfig
static func _ipconfig(net: Dictionary, sw: Array) -> String:
	var dhcp_down := _no_lease(net)
	for w in sw:
		if not w in ["all", "renew", "flushdns", "release"]:
			return "Error: unrecognized or incomplete command line."
	if "release" in sw:
		return "(Better not: releasing the lease would cut this PC off mid-call. Try ipconfig /renew.)"
	if "flushdns" in sw:
		return "Windows IP Configuration\n\nSuccessfully flushed the DNS Resolver Cache."
	if "renew" in sw and net.fault == "renew":  # the DHCP server answers again: take the new lease
		net.fault = "ok"
		net.ip = net.lease_ip
		dhcp_down = false
		_saw(net, "lease")
	elif "renew" in sw and dhcp_down:
		_saw(net, "apipa")
		return "Windows IP Configuration\n\nAn error occurred while renewing interface Ethernet : unable to contact your DHCP server. Request has timed out."
	var all := "all" in sw
	var s := "Windows IP Configuration\n\n"
	if all:
		s += "   Host Name . . . . . . . . . . . . : %s\n\n" % net.host
	s += "Ethernet adapter Ethernet:\n\n"
	if dhcp_down:
		_saw(net, "apipa")
		s += "   Connection-specific DNS Suffix  . :\n"
		if all:
			s += "   DHCP Enabled. . . . . . . . . . . : Yes\n   Autoconfiguration Enabled . . . . : Yes\n"
		s += "   Autoconfiguration IPv4 Address. . : %s\n   Subnet Mask . . . . . . . . . . . : 255.255.0.0\n   Default Gateway . . . . . . . . . :" % net.ip
		return s
	s += "   Connection-specific DNS Suffix  . : %s\n" % net.domain
	if all:
		s += "   DHCP Enabled. . . . . . . . . . . : Yes\n"
	s += "   IPv4 Address. . . . . . . . . . . : %s\n   Subnet Mask . . . . . . . . . . . : 255.255.255.0\n   Default Gateway . . . . . . . . . : %s" % [net.ip, net.gw]
	if all:
		s += "\n   DHCP Server . . . . . . . . . . . : %s\n   DNS Servers . . . . . . . . . . . : %s" % [net.dc, net.dc]
	return s


# ------------------------------------------------------------------ name lookup
## Returns the IP for a target, "" if the name can't be resolved.
static func _resolve(net: Dictionary, target: String) -> String:
	if target.is_valid_ip_address():
		return target
	if target == "localhost":
		return "127.0.0.1"
	if _no_lease(net):
		return ""  # no lease, so no DNS server configured
	if _fqdn(net, target) != "":
		return net.dc  # the DC answers for its own zone even when forwarding is broken
	return _public_ip(target) if net.fault == "ok" else ""  # every fault in this ticket breaks external names


## No DHCP lease on this PC (169.254 address, no gateway or DNS server).
static func _no_lease(net: Dictionary) -> bool:
	return net.fault == "dhcp" or net.fault == "renew"


## The DC's full name if target names it (short name, FQDN or the AD domain), else "".
static func _fqdn(net: Dictionary, target: String) -> String:
	if target == net.dns_name.get_slice(".", 0) or target == net.dns_name:
		return net.dns_name
	return net.domain if target == net.domain else ""


## A stand-in public address for an outside name (only shown when querying a public resolver).
static func _public_ip(name: String) -> String:
	return "192.0.2.%d" % (1 + absi(name.hash()) % 250)


static func _where(net: Dictionary, ip: String) -> String:
	if ip.begins_with("127."):
		return "self"
	if _no_lease(net):
		if ip == net.ip:
			return "self"
		return "lan_missing" if ip.begins_with("169.254.") else "noroute"
	if ip == net.ip:
		return "self"
	if ip == net.gw or ip == net.dc:
		return "lan"
	if ip.begins_with("192.168.1."):
		return "lan_missing"
	if _private(ip):
		return "private"  # another private network: nothing here routes to it, whatever the fault
	return "internet"


static func _ping(net: Dictionary, args: Array) -> String:
	var target: String = args[0]
	var ip := _resolve(net, target)
	if ip == "":
		_name_failed(net)
		return "Ping request could not find host %s. Please check the name and try again." % target
	var where := _where(net, ip)
	if where == "noroute":
		return "Pinging %s with 32 bytes of data:\nPING: transmit failed. General failure.\nPING: transmit failed. General failure.\nPING: transmit failed. General failure.\nPING: transmit failed. General failure.\n\nPing statistics for %s:\n    Packets: Sent = 4, Received = 0, Lost = 4 (100%% loss)," % [ip, ip]
	var shown: String = _fqdn(net, target) if _fqdn(net, target) != "" else target
	var s := "Pinging %s with 32 bytes of data:\n" % (ip if target == ip else "%s [%s]" % [shown, ip])
	var got := 4
	var times: Array = []
	for i in 4:
		match where:
			"self", "lan":
				s += "Reply from %s: bytes=32 time<1ms TTL=%d\n" % [ip, 64 if ip == net.gw else 128]
				times.append(0)
			"lan_missing":
				s += "Reply from %s: Destination host unreachable.\n" % net.ip
			"private":
				s += "Request timed out.\n"
				got = 0
			_:
				if net.fault == "wan":
					s += "Request timed out.\n"
					got = 0
					_saw(net, "ip_dead")
				else:
					_reached(net, target)
					var ms: int = net.ms + [0, 1, 0, 2][i]
					s += "Reply from %s: bytes=32 time=%dms TTL=%d\n" % [ip, ms, 64 - TRANSIT_HOPS]
					times.append(ms)
	# A "host unreachable" reply still counts as received in Windows' statistics.
	s += "\nPing statistics for %s:\n    Packets: Sent = 4, Received = %d, Lost = %d (%d%% loss)," % [ip, got, 4 - got, (4 - got) * 25]
	if not times.is_empty():
		var lo: int = times.min()
		var hi: int = times.max()
		var avg: int = roundi(float(times.reduce(func(a, b): return a + b, 0)) / times.size())
		s += "\nApproximate round trip times in milli-seconds:\n    Minimum = %dms, Maximum = %dms, Average = %dms" % [lo, hi, avg]
	return s


static func _nslookup(net: Dictionary, args: Array) -> String:
	var target: String = args[0]
	var server: String = args[1] if args.size() > 1 else ""
	if server == net.dc or _fqdn(net, server) == net.dns_name:
		server = ""  # asking the DC explicitly is the same as the default
	if server != "":
		return _nslookup_public(net, target, server)
	if _no_lease(net):
		return "*** Default servers are not available\nServer:  UnKnown\nAddress:  127.0.0.1\n\n*** UnKnown can't find %s: No response from server" % target
	var s := "Server:  %s\nAddress:  %s\n\n" % [net.dns_name, net.dc]
	if target == net.dc:  # reverse lookup of the DC itself
		return s + "Name:    %s\nAddress:  %s" % [net.dns_name, target]
	if target.is_valid_ip_address() and _where(net, target) != "internet":
		return s + "*** %s can't find %s: Non-existent domain" % [net.dns_name, target]
	if _fqdn(net, target) != "":
		return s + "Name:    %s\nAddress:  %s" % [_fqdn(net, target), net.dc]
	if net.fault == "wan" or net.fault == "dns":
		_name_failed(net)
	if net.fault == "wan":
		return s + "DNS request timed out.\n    timeout was 2 seconds.\n*** Request to %s timed-out" % net.dns_name
	if net.fault == "ok":
		_saw(net, "names")  # DC01 forwarded an outside query and got an answer back
		if target.is_valid_ip_address():  # reverse lookup of a public address
			var ptr: String = {"1.1.1.1": "one.one.one.one", "8.8.8.8": "dns.google"}.get(target, "")
			return s + ("Non-authoritative answer:\nName:    %s\nAddress:  %s" % [ptr, target] if ptr != "" else "*** %s can't find %s: Non-existent domain" % [net.dns_name, target])
		return s + "Non-authoritative answer:\nName:    %s\nAddress:  %s" % [target, _public_ip(target)]
	return s + "*** %s can't find %s: Server failed" % [net.dns_name, target]


## nslookup <name> <server> against an outside resolver (e.g. 8.8.8.8): proves whether it's the DC.
static func _nslookup_public(net: Dictionary, target: String, server: String) -> String:
	var ip: String = server if server.is_valid_ip_address() else ""
	if ip == "" or _where(net, ip) != "internet":
		if ip == "":
			return "*** Can't find address for server %s: Server failed" % server
		return "DNS request timed out.\n    timeout was 2 seconds.\nServer:  UnKnown\nAddress:  %s\n\nDNS request timed out.\n    timeout was 2 seconds.\n*** Request to UnKnown timed-out" % ip
	if net.fault != "dns" and net.fault != "ok":  # WAN down (or no route): nothing outside answers
		if net.fault == "wan":
			_saw(net, "ip_dead")
		return "DNS request timed out.\n    timeout was 2 seconds.\nServer:  UnKnown\nAddress:  %s\n\nDNS request timed out.\n    timeout was 2 seconds.\n*** Request to UnKnown timed-out" % ip
	var s := "Server:  UnKnown\nAddress:  %s\n\n" % ip
	_saw(net, "outside" if net.fault == "ok" else "ip_ok")  # the query reached a server on the internet
	if target.is_valid_ip_address() or _fqdn(net, target) != "":
		return s + "*** UnKnown can't find %s: Non-existent domain" % target
	return s + "Non-authoritative answer:\nName:    %s\nAddress:  %s" % [target, _public_ip(target)]


## Routers between the office gateway and an internet host (sets tracert hops and ping TTL).
const TRANSIT_HOPS := 4


static func _tracert(net: Dictionary, args: Array) -> String:
	var target: String = args[0]
	var ip := _resolve(net, target)
	if ip == "":
		_name_failed(net)
		return "Unable to resolve target system name %s." % target
	var shown: String = _fqdn(net, target) if _fqdn(net, target) != "" else target
	var s := ("Tracing route to %s over a maximum of 30 hops\n\n" % ip if target == ip
		else "Tracing route to %s [%s]\nover a maximum of 30 hops:\n\n" % [shown, ip])
	var where := _where(net, ip)
	match where:
		"noroute":
			return s + "  1     Transmit error: code 1231.\n\nTrace complete."
		"self", "lan":
			return s + "  1    <1 ms    <1 ms    <1 ms  %s\n\nTrace complete." % ip
		"lan_missing":
			return s + "  1  %s  reports: Destination host unreachable.\n\nTrace complete." % net.ip
	s += "  1    <1 ms    <1 ms    <1 ms  %s\n" % net.gw
	if where == "private":  # the gateway has nowhere to send it
		for h in range(2, 6):
			s += "  %d     *        *        *     Request timed out.\n" % h
		return s + "(stopped: nothing answers past the gateway)"
	if net.fault == "wan":
		_saw(net, "ip_dead")
		for h in range(2, 6):
			s += "  %d     *        *        *     Request timed out.\n" % h
		return s + "(stopped: nothing answers past the gateway)"
	# ISP edge, two transit routers (documentation addresses), then the target.
	var hops: Array = [net.isp_hop, "198.51.100.1", "203.0.113.1", ip]
	for h in hops.size():
		var ms: int = maxi(1, net.ms - 6 + h * 2) if h < hops.size() - 1 else net.ms
		s += "  %d  %s  %s  %s  %s\n" % [h + 2, _ms(ms), _ms(ms + 1), _ms(ms), hops[h]]
	_reached(net, target)
	return s + "\nTrace complete."


## Private or link-local addresses off this subnet (10/8, 172.16/12, 192.168/16, 169.254/16):
## not the internet, so they prove nothing either way.
static func _private(ip: String) -> bool:
	var o := ip.split(".")
	if o.size() != 4:
		return false
	var a := int(o[0])
	var b := int(o[1])
	return a == 10 or (a == 172 and b >= 16 and b <= 31) or (a == 192 and b == 168) or (a == 169 and b == 254)


## An outside name that didn't resolve, on a PC that has a lease (so it did ask DC01).
static func _name_failed(net: Dictionary) -> void:
	if not _no_lease(net):
		_saw(net, "name_fail")


## An internet host answered (ping replies, tracert completes).
static func _reached(net: Dictionary, target: String) -> void:
	if net.fault == "ok":
		_saw(net, "outside")
		if not target.is_valid_ip_address():
			_saw(net, "names")  # its name resolved through DC01 first
	else:
		_saw(net, "ip_ok")


static func _ms(n: int) -> String:
	return ("%d ms" % n).lpad(7)
