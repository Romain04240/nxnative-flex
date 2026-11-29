import Darwin
import Foundation

struct KeyUse {
    let cache: URL

    private var directory: URL { cache.appendingPathComponent("KeyUses", isDirectory: true) }

    func begin() throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let parent = try openOwnedDirectory(directory)
        defer { close(parent) }
        let use = directory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: use, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let fd = open(use.appendingPathComponent("lease").path, O_RDWR | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else {
            try? fm.removeItem(at: use)
            throw FlexError("Could not create the private key file.")
        }
        close(fd)
        return use
    }

    func recover() -> Bool {
        let fm = FileManager.default
        var info = stat()
        if lstat(directory.path, &info) != 0, errno == ENOENT { return true }
        guard let parent = try? openOwnedDirectory(directory) else { return false }
        close(parent)
        guard let uses = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return false }
        // Attempt every recorded cleanup even when one use is still active.
        var complete = true
        for use in uses where UUID(uuidString: use.lastPathComponent) != nil {
            do { try finish(use) }
            catch { complete = false }
        }
        return complete
    }

    func finish(_ use: URL) throws {
        let dir = try openOwnedDirectory(use)
        defer { close(dir) }
        let fd = openat(dir, "lease", O_RDWR | O_CLOEXEC | O_NOFOLLOW)
        if fd == -1, errno == ENOENT {
            guard unlinkat(dir, "prod.keys", 0) == 0 || errno == ENOENT,
                  rmdir(use.path) == 0 else { throw Self.pending }
            return
        }
        guard fd >= 0 else { throw Self.pending }
        defer { close(fd) }
        var info = stat()
        guard flock(fd, LOCK_EX | LOCK_NB) == 0, fstat(fd, &info) == 0,
              info.st_uid == getuid(), (info.st_mode & S_IFMT) == S_IFREG else { throw Self.pending }
        guard unlinkat(dir, "prod.keys", 0) == 0 || errno == ENOENT else { throw Self.pending }
        // A crashed supervisor can leave an unresolved reader. A reboot closes all old descriptors.
        if info.st_size != 0 {
            var previous = [UInt8](repeating: 0, count: 36)
            guard pread(fd, &previous, previous.count, 0) == previous.count,
                  let boot = String(bytes: previous, encoding: .utf8).flatMap(UUID.init(uuidString:)),
                  let current = Self.bootSession(), boot != current else { throw Self.pending }
        }
        guard unlinkat(dir, "lease", 0) == 0, rmdir(use.path) == 0 else { throw Self.pending }
    }

    static var pending: FlexError { FlexError("Private key cleanup is pending.") }

    private static func bootSession() -> UUID? {
        var buffer = [UInt8](repeating: 0, count: 37)
        var length = buffer.count
        guard sysctlbyname("kern.bootsessionuuid", &buffer, &length, nil, 0) == 0, length == buffer.count else { return nil }
        return String(bytes: buffer.dropLast(), encoding: .utf8).flatMap(UUID.init(uuidString:))
    }

    private func openOwnedDirectory(_ url: URL) throws -> Int32 {
        let fd = open(url.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard fd >= 0 else { throw Self.pending }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == getuid() else {
            close(fd)
            throw Self.pending
        }
        return fd
    }

    // NxNative requires a pathname. This supervisor owns that file and watches Flex independently.
    static let supervisor = #"""
    import contextlib, ctypes, fcntl, os, select, signal, struct, subprocess, sys, time, uuid

    use, parent, size, executable, *args = sys.argv[1:]
    parent = int(parent)
    size = int(size)
    stopped = False
    owner = uuid.uuid4().hex
    engine_grace = 7.5  # NxNative allows five seconds to stop its tools and two to reap them.
    libc = ctypes.CDLL(None)
    libc.sysctl.argtypes = [ctypes.POINTER(ctypes.c_int), ctypes.c_uint, ctypes.c_void_p,
                            ctypes.POINTER(ctypes.c_size_t), ctypes.c_void_p, ctypes.c_size_t]

    def stop(*_):
        global stopped
        stopped = True

    def key_readers(identity):
        # Match the open file itself, even if a reader changed sessions or lost its parent.
        rows = subprocess.check_output(
            ["/usr/sbin/lsof", "-nP", "-a", "-u", str(os.getuid()), "-F0pDi"],
            stderr=subprocess.DEVNULL, env={"LC_ALL": "C"}, timeout=1
        )
        device = ("D" + hex(identity.st_dev)).encode()
        inode = ("i" + str(identity.st_ino)).encode()
        readers = set()
        pid = None
        for row in rows.splitlines():
            fields = row.split(b"\0")
            if fields[0].startswith(b"p"):
                pid = int(fields[0][1:])
            elif pid is not None and device in fields and inode in fields:
                readers.add(pid)
        # The supervisor retains its own FD to prevent inode reuse and verify scan visibility.
        if os.getpid() not in readers:
            raise OSError("Private key readers could not be verified")
        return readers - {os.getpid()}

    def signal_group(pgid, sig):
        try:
            os.killpg(pgid, sig)
        except (ProcessLookupError, PermissionError):
            # macOS can reject signalling a group whose leader is already a zombie.
            # The caller still checks for live group members before clearing the lease.
            pass

    def watch_engine(child):
        # Leave the leader unreaped until the owned group has been stopped.
        with contextlib.closing(select.kqueue()) as queue:
            event = select.kevent(child.pid, filter=select.KQ_FILTER_PROC,
                                  flags=select.KQ_EV_ADD | select.KQ_EV_ONESHOT, fflags=select.KQ_NOTE_EXIT)
            try:
                queue.control([event], 0, 0)
            except ProcessLookupError:
                return
            while not stopped and os.getppid() == parent:
                if queue.control(None, 1, 0.15):
                    return

    def live_processes():
        snapshot = subprocess.check_output(
            ["/bin/ps", "-ax", "-o", "pid=,pgid=,uid=,stat="], env={"LC_ALL": "C"}, timeout=0.5
        )
        return {int(pid): int(group)
                for pid, group, uid, state in (row.split() for row in snapshot.splitlines() if row.strip())
                if int(uid) == os.getuid() and not state.startswith(b"Z")}

    def group_stopped(pgid, seconds, leader_only=False):
        deadline = time.monotonic() + seconds
        while True:
            processes = live_processes()
            if pgid not in (processes if leader_only else processes.values()):
                return True
            if time.monotonic() >= deadline:
                return False
            time.sleep(0.1)

    def stop_engine(child):
        pgid = child.pid
        try:
            signal_group(pgid, signal.SIGTERM)
            try:
                group_stopped(pgid, engine_grace, leader_only=True)
            except (OSError, ValueError, subprocess.SubprocessError):
                time.sleep(engine_grace)
            signal_group(pgid, signal.SIGKILL)
            return group_stopped(pgid, 2)
        except (OSError, ValueError, subprocess.SubprocessError):
            return False
        finally:
            try:
                child.wait(timeout=2)
            except subprocess.TimeoutExpired:
                pass

    def owns_worker(pid):
        # Darwin KERN_PROCARGS2 returns argc, argv and environment as separate fields.
        query = (ctypes.c_int * 3)(1, 49, pid)
        length = ctypes.c_size_t()
        if libc.sysctl(query, 3, None, ctypes.byref(length), None, 0) or not length.value:
            return False
        buffer = ctypes.create_string_buffer(length.value)
        if libc.sysctl(query, 3, buffer, ctypes.byref(length), None, 0):
            return False
        data = buffer.raw[:length.value]
        try:
            argc, = struct.unpack_from("=i", data)
            if argc < 1:
                return False
            arguments = data[data.index(b"\0", 4) + 1:].lstrip(b"\0")
            environment = arguments.split(b"\0", argc)[argc]
        except (ValueError, IndexError, struct.error):
            return False
        return ("FLEX_KEY_USE_OWNER=" + owner).encode() in environment.split(b"\0")

    def drain_workers_and_readers(identity, parent_pid):
        started = time.monotonic()
        while time.monotonic() - started < 8:
            try:
                workers = {pid for pid in live_processes()
                           if pid not in (parent_pid, os.getpid()) and owns_worker(pid)}
            except (OSError, ValueError, subprocess.SubprocessError):
                workers = None
            for pid in workers or ():
                try:
                    if owns_worker(pid):
                        os.kill(pid, signal.SIGTERM if time.monotonic() - started < 1 else signal.SIGKILL)
                except ProcessLookupError:
                    pass
            try:
                readers = key_readers(identity)
            except (OSError, ValueError, subprocess.SubprocessError):
                readers = None
            if workers == set() and readers == set():
                return True
            time.sleep(0.1)
        return False

    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)
    signal.signal(signal.SIGHUP, stop)
    lease = os.open(os.path.join(use, "lease"), os.O_RDWR | os.O_NOFOLLOW)
    fcntl.flock(lease, fcntl.LOCK_EX | fcntl.LOCK_NB)
    key = os.path.join(use, "prod.keys")
    child = None
    fd = None
    try:
        if stopped or os.getppid() != parent:
            sys.exit(130)
        data = sys.stdin.buffer.read(128 * 1024 + 1)
        if stopped or os.getppid() != parent or not data or len(data) != size:
            sys.exit(130)
        boot = subprocess.check_output(["/usr/sbin/sysctl", "-n", "kern.bootsessionuuid"], timeout=1).strip()
        uuid.UUID(boot.decode())
        if os.write(lease, boot) != len(boot):
            raise OSError("Private key lease could not be saved")
        os.fsync(lease)
        if stopped or os.getppid() != parent:
            sys.exit(130)
        fd = os.open(key, os.O_RDWR | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
        with os.fdopen(os.dup(fd), "wb") as output:
            output.write(data)
        del data
        if stopped or os.getppid() != parent:
            sys.exit(130)
        child = subprocess.Popen([executable, *args, "--keys", key], stdin=subprocess.DEVNULL,
                                 env=dict(os.environ, FLEX_KEY_USE_OWNER=owner), start_new_session=True)
        watch_engine(child)
    finally:
        try:
            os.unlink(key)
        except FileNotFoundError:
            pass
        finally:
            engine_stopped = child is None or stop_engine(child)
            readers_stopped = fd is None or drain_workers_and_readers(os.fstat(fd), parent)
            if engine_stopped and readers_stopped:
                os.ftruncate(lease, 0)
            else:
                sys.exit(1)
            if fd is not None:
                os.close(fd)
            os.close(lease)
    sys.exit(child.returncode if child is not None else 130)
    """#
}
