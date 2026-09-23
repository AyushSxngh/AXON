"""One GPU execution thread; triage jobs precede queued generation chunks."""
from concurrent.futures import Future, TimeoutError as FutureTimeout
from itertools import count
from queue import PriorityQueue
from threading import Lock, Thread


class GPUWorker:
    def __init__(self):
        self._queue = PriorityQueue()
        self._sequence = count()
        self._lock = Lock()
        self._closed = False
        self._thread = Thread(target=self._work, name='laya-gpu', daemon=True)
        self._thread.start()

    def submit(self, function, *, priority=0):
        future = Future()
        with self._lock:
            if self._closed:
                raise RuntimeError('GPU worker is closed')
            self._queue.put((priority, next(self._sequence), function, future))
        return future

    def run(self, function, *, priority=0, timeout=None):
        future = self.submit(function, priority=priority)
        try:
            return future.result(timeout=timeout)
        except FutureTimeout:
            future.cancel()  # A running GPU operation finishes; queued work is skipped.
            raise TimeoutError('Generation timed out') from None

    def _work(self):
        while True:
            _, _, function, future = self._queue.get()
            if function is None:
                return
            if future.set_running_or_notify_cancel():
                try:
                    future.set_result(function())
                except BaseException as error:
                    future.set_exception(error)

    def close(self):
        with self._lock:
            if self._closed:
                return
            self._closed = True
            self._queue.put((float('inf'), next(self._sequence), None, Future()))
        self._thread.join()
