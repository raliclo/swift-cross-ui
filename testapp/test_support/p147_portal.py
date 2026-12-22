#!/usr/bin/env python3
# A stand-in for xdg-desktop-portal's Location interface on the session bus, moving round P147's
# route. Its one argument is the answer to Start: 0 the user allows, 1 the user refuses. Prints each
# call. The interface is that of data/org.freedesktop.portal.Location.xml.
#   python3 testapp/test_support/p147_portal.py 0
#
# session bus 上 xdg-desktop-portal Location 介面的替身，沿 P147 的路線移動。唯一的引數是對 Start 的回答:0 表示使用者允許,1 表示拒絕。
# 印出每個呼叫。介面與 data/org.freedesktop.portal.Location.xml 相同。
import math
import sys
import time

import gi

from gi.repository import Gio, GLib

ROUTE = [(51.50800, -0.12800), (51.50805, -0.12800), (51.51380, -0.09840), (51.51385, -0.09840)]
PATH = "/org/freedesktop/portal/desktop"
XML = """<node><interface name="org.freedesktop.portal.Location">
<method name="CreateSession"><arg type="a{sv}" direction="in"/><arg type="o" direction="out"/></method>
<method name="Start"><arg type="o" direction="in"/><arg type="s" direction="in"/>
<arg type="a{sv}" direction="in"/><arg type="o" direction="out"/></method>
<signal name="LocationUpdated"><arg type="o"/><arg type="a{sv}"/></signal>
</interface></node>"""
SESSION_XML = """<node><interface name="org.freedesktop.portal.Session">
<method name="Close"/></interface></node>"""
answer = int(sys.argv[1])
sessions = {}


def say(text):
    print(text, flush=True)


def metres(a, b):
    x = math.radians(b[1] - a[1]) * math.cos(math.radians(a[0]))
    return 6371008.8 * math.hypot(x, math.radians(b[0] - a[0]))


def move():
    place = ROUTE[int(time.monotonic() / 2) % 4]
    for path, session in sessions.items():
        if not session["started"]:
            continue
        last = session["last"]
        if last is not None and (last == place or metres(last, place) < session["distance"]):
            continue
        session["last"] = place
        location = {"Latitude": GLib.Variant("d", place[0]), "Longitude": GLib.Variant("d", place[1]),
                    "Accuracy": GLib.Variant("d", 5.0), "Speed": GLib.Variant("d", -1.0),
                    "Heading": GLib.Variant("d", -1.0),
                    "Timestamp": GLib.Variant("(tt)", (int(time.time()), 0))}
        bus.emit_signal(session["client"], PATH, "org.freedesktop.portal.Location",
                        "LocationUpdated", GLib.Variant("(oa{sv})", (path, location)))
    return True


def closed(connection, sender, path, interface, method, parameters, invocation):
    say("Close %s" % path)
    session = sessions.pop(path, None)
    invocation.return_value(None)
    if session:
        connection.unregister_object(session["object"])


def called(connection, sender, path, interface, method, parameters, invocation):
    client = sender[1:].replace(".", "_")
    if method == "CreateSession":
        options = parameters.unpack()[0]
        say("CreateSession %s" % options)
        session = "%s/session/%s/%s" % (PATH, client, options["session_handle_token"])
        registered = connection.register_object(
            session, Gio.DBusNodeInfo.new_for_xml(SESSION_XML).interfaces[0], closed, None, None)
        sessions[session] = {"client": sender, "started": False, "last": None,
                             "distance": options.get("distance-threshold", 0), "object": registered}
        invocation.return_value(GLib.Variant("(o)", (session,)))
    else:
        session, _, options = parameters.unpack()
        say("Start %s -> %d" % (session, answer))
        request = "%s/request/%s/%s" % (PATH, client, options["handle_token"])
        invocation.return_value(GLib.Variant("(o)", (request,)))
        connection.emit_signal(sender, request, "org.freedesktop.portal.Request", "Response",
                               GLib.Variant("(ua{sv})", (answer, {})))
        sessions[session]["started"] = answer == 0


bus = Gio.bus_get_sync(Gio.BusType.SESSION)
bus.register_object(PATH, Gio.DBusNodeInfo.new_for_xml(XML).interfaces[0], called, None, None)
Gio.bus_own_name_on_connection(bus, "org.freedesktop.portal.Desktop", Gio.BusNameOwnerFlags.NONE,
                               lambda *_: say("ready"), lambda *_: sys.exit("name lost"))
GLib.timeout_add(250, move)
GLib.MainLoop().run()
