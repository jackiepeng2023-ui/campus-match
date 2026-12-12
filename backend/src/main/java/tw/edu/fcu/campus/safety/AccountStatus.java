package tw.edu.fcu.campus.safety;

import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Component;
import tw.edu.fcu.campus.common.Db;

import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.function.IntFunction;
import java.util.function.LongSupplier;

/**
 * 帳號狀態（FR-24）：停權、已刪除。每個帶登入憑證的請求都看一次，結果在記憶體留 60 秒；
 * 停權、解除停權、示範資料重置時立刻清掉，所以在同一台主機上是立即生效，60 秒只是多台主機時的上限。
 */
@Component
public class AccountStatus {
    public record State(boolean gone, boolean suspended, String reason) {
        public static final State ACTIVE = new State(false, false, null);
        public static final State GONE = new State(true, false, null);
    }

    static final long TTL_MS = 60_000;
    private record Entry(State state, long at) {}

    private final IntFunction<State> loader;
    private final LongSupplier now;
    private final Map<Integer, Entry> cache = new ConcurrentHashMap<>();

    @Autowired
    public AccountStatus(Db db) { this(uid -> load(db, uid), System::currentTimeMillis); }

    AccountStatus(IntFunction<State> loader, LongSupplier now) { this.loader = loader; this.now = now; }

    static State load(Db db, int uid) {
        var r = db.one("SELECT deidentified_at, suspended_at, suspend_reason FROM users WHERE id = :u", "u", uid);
        if (r == null || r.get("deidentified_at") != null) return State.GONE;
        if (r.get("suspended_at") != null) return new State(false, true, (String) r.get("suspend_reason"));
        return State.ACTIVE;
    }

    public State of(int uid) {
        long t = now.getAsLong();
        Entry e = cache.get(uid);
        if (e != null && t - e.at() < TTL_MS) return e.state();
        State s = loader.apply(uid);
        cache.put(uid, new Entry(s, t));
        if (cache.size() > 20_000) cache.values().removeIf(x -> t - x.at() >= TTL_MS);
        return s;
    }

    public void forget(int uid) { cache.remove(uid); }

    public void clear() { cache.clear(); }
}
