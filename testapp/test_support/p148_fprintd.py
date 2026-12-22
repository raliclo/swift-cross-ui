#!/usr/bin/env python3
# A stand-in for fprintd (net.reactivated.Fprint) on the bus in DBUS_SYSTEM_BUS_ADDRESS. The
# arguments are the answers to each VerifyStart in turn, "match" or "no-match"; "none" alone is a
# machine without a reader, "empty" a reader without a finger. Prints each call.
#   python3 testapp/test_support/p148_fprintd.py no-match match
#
# DBUS_SYSTEM_BUS_ADDRESS 那個 bus 上 fprintd(net.reactivated.Fprint)的替身。引數依序是每次 VerifyStart 的回答，「match」或
# 「no-match」;單獨的「none」是沒有辨識器的機器，「empty」是沒有登錄指紋的辨識器。印出每個呼叫。
import sys

import gi

from gi.repository import Gio, GLib

NAME = "net.reactivated.Fprint"
DEVICE = "/net/reactivated/Fprint/Device/0"
MANAGER_XML = """<node><interface name="net.reactivated.Fprint.Manager">
<method name="GetDefaultDevice"><arg type="o" direction="out"/></method></interface></node>"""
DEVICE_XML = """<node><interface name="net.reactivated.Fprint.Device">
<method name="ListEnrolledFingers"><arg type="s" direction="in"/><arg type="as" direction="out"/></method>
<method name="Claim"><arg type="s" direction="in"/></method><method name="Release"/>
<method name="VerifyStart"><arg type="s" direction="in"/></method><method name="VerifyStop"/>
<signal name="VerifyStatus"><arg type="s"/><arg type="b"/></signal></interface></node>"""
answers = sys.argv[1:]
claimed = False


def say(text):
    print(text, flush=True)


def error(invocation, name, text):
    invocation.return_dbus_error(NAME + ".Error." + name, text)


def manager(connection, sender, path, interface, method, parameters, invocation):
    say(method)
    if answers == ["none"]:
        error(invocation, "NoSuchDevice", "No devices available")
    else:
        invocation.return_value(GLib.Variant("(o)", (DEVICE,)))


def verified(connection, sender, result):
    say("VerifyStatus verify-%s" % result)
    connection.emit_signal(sender, DEVICE, NAME + ".Device", "VerifyStatus",
                           GLib.Variant("(sb)", ("verify-" + result, True)))


def device(connection, sender, path, interface, method, parameters, invocation):
    global claimed
    say("%s %s" % (method, parameters.unpack()))
    if method == "ListEnrolledFingers":
        if answers == ["empty"]:
            error(invocation, "NoEnrolledPrints", "Failed to discover prints")
        else:
            invocation.return_value(GLib.Variant("(as)", (["right-index-finger"],)))
        return
    if method == "VerifyStart" and not claimed:
        error(invocation, "ClaimDevice", "Device was not claimed before use")
        return
    claimed = method == "Claim" or (claimed and method != "Release")
    invocation.return_value(None)
    if method == "VerifyStart" and answers:
        result = answers.pop(0)
        GLib.timeout_add(700, lambda: verified(connection, sender, result))


bus = Gio.bus_get_sync(Gio.BusType.SYSTEM)
bus.register_object("/net/reactivated/Fprint/Manager",
                    Gio.DBusNodeInfo.new_for_xml(MANAGER_XML).interfaces[0], manager, None, None)
bus.register_object(DEVICE, Gio.DBusNodeInfo.new_for_xml(DEVICE_XML).interfaces[0], device, None, None)
Gio.bus_own_name_on_connection(bus, NAME, Gio.BusNameOwnerFlags.NONE, lambda *_: say("ready"),
                               lambda *_: sys.exit("name lost"))
GLib.MainLoop().run()
