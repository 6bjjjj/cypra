# DEADLOCK THAT CANNOT BE AVOIDED: Channel has only the blocking send() and recv(). No try_send, try_recv, recv(timeout=), len(ch).
# expected: a way to notice a full (or empty) channel, like queue.put_nowait / get_nowait / get(timeout=) in Python
# happens:  a hub that writes to its clients' outboxes blocks for ever as soon as one client is slow, and with it all others.
#           Polling for cancellation is impossible as well: the only non-blocking question is Task.done(), so a cancel token
#           needs a helper thread that waits on a channel (see jobs/jobs/cancel.cyp).
c = Channel[int](1)
c.send(1)
print("full")
print(c.try_send(2))
