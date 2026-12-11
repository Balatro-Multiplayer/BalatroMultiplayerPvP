#!/usr/bin/env python3
"""A TCP relay one test client talks to instead of the server, so a test can take
its network away without touching the game (scripts/run_net_drop_pair.sh).

    python3 scripts/net_relay.py LISTEN_PORT TARGET_PORT MODE_FILE LOG_FILE

MODE_FILE holds one word, re-read every 0.1 s:
  open  relay both ways (also the mode when the file is missing)
  cut   close every relayed connection and refuse new ones (closed on accept):
        what the game sees when the network goes down
Every change and every connection is logged with a wall-clock time.
"""
import asyncio
import sys
import time

LISTEN, TARGET, MODE_FILE, LOG_FILE = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3], sys.argv[4]
HOST = "127.0.0.1"

log_out = open(LOG_FILE, "a", buffering=1)
links = set()  # (reader_task, writers) per relayed connection
mode = "open"


def log(message):
    log_out.write("%.2f %s\n" % (time.time(), message))


def read_mode():
    try:
        with open(MODE_FILE) as f:
            word = f.read().strip()
    except FileNotFoundError:
        return "open"
    return word if word in ("open", "cut") else "open"


async def pipe(reader, writer):
    try:
        while True:
            data = await reader.read(65536)
            if not data:
                break
            writer.write(data)
            await writer.drain()
    except (ConnectionError, asyncio.CancelledError):
        pass
    finally:
        try:
            writer.close()
        except Exception:
            pass


async def handle(client_reader, client_writer):
    if mode == "cut":
        log("refused a connection (cut)")
        client_writer.transport.abort()
        return
    try:
        server_reader, server_writer = await asyncio.open_connection(HOST, TARGET)
    except OSError as e:
        log("server unreachable: %s" % e)
        client_writer.transport.abort()
        return
    log("connection opened")
    writers = (client_writer, server_writer)
    tasks = [
        asyncio.ensure_future(pipe(client_reader, server_writer)),
        asyncio.ensure_future(pipe(server_reader, client_writer)),
    ]
    link = (tuple(tasks), writers)
    links.add(link)
    try:
        await asyncio.wait(tasks, return_when=asyncio.FIRST_COMPLETED)
    finally:
        for task in tasks:
            task.cancel()
        for w in writers:
            try:
                w.transport.abort()
            except Exception:
                pass
        links.discard(link)


async def watch_mode():
    global mode
    while True:
        new = read_mode()
        if new != mode:
            mode = new
            log("mode %s (%d live connections)" % (mode, len(links)))
            if mode == "cut":
                for tasks, writers in list(links):
                    for w in writers:
                        try:
                            w.transport.abort()
                        except Exception:
                            pass
                    for task in tasks:
                        task.cancel()
        await asyncio.sleep(0.1)


async def main():
    server = await asyncio.start_server(handle, HOST, LISTEN)
    log("listening on %d -> %d" % (LISTEN, TARGET))
    async with server:
        await asyncio.gather(server.serve_forever(), watch_mode())


asyncio.run(main())
