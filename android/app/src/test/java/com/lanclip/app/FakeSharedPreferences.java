package com.lanclip.app;

import android.content.SharedPreferences;

import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Set;

/**
 * In-memory SharedPreferences for JVM tests of Prefs' persistence mapping (no Android runtime).
 * Editor edits are staged and applied atomically on commit()/apply(); reads and writes are
 * synchronized like the real synchronous commit path used by pending/pairing state.
 */
final class FakeSharedPreferences implements SharedPreferences {

    private final Map<String, Object> data = new LinkedHashMap<>();

    synchronized Map<String, Object> snapshot() {
        return new LinkedHashMap<>(data);
    }

    @Override
    public synchronized Map<String, ?> getAll() {
        return new LinkedHashMap<>(data);
    }

    @Override
    public synchronized String getString(String key, String defValue) {
        Object value = data.get(key);
        return value instanceof String ? (String) value : defValue;
    }

    @SuppressWarnings("unchecked")
    @Override
    public synchronized Set<String> getStringSet(String key, Set<String> defValues) {
        Object value = data.get(key);
        return value instanceof Set ? new HashSet<>((Set<String>) value) : defValues;
    }

    @Override
    public synchronized int getInt(String key, int defValue) {
        Object value = data.get(key);
        return value instanceof Integer ? (Integer) value : defValue;
    }

    @Override
    public synchronized long getLong(String key, long defValue) {
        Object value = data.get(key);
        return value instanceof Long ? (Long) value : defValue;
    }

    @Override
    public synchronized float getFloat(String key, float defValue) {
        Object value = data.get(key);
        return value instanceof Float ? (Float) value : defValue;
    }

    @Override
    public synchronized boolean getBoolean(String key, boolean defValue) {
        Object value = data.get(key);
        return value instanceof Boolean ? (Boolean) value : defValue;
    }

    @Override
    public synchronized boolean contains(String key) {
        return data.containsKey(key);
    }

    @Override
    public Editor edit() {
        return new EditorImpl();
    }

    @Override
    public void registerOnSharedPreferenceChangeListener(OnSharedPreferenceChangeListener listener) {
        // not needed for tests
    }

    @Override
    public void unregisterOnSharedPreferenceChangeListener(OnSharedPreferenceChangeListener listener) {
        // not needed for tests
    }

    private final class EditorImpl implements Editor {
        private final Map<String, Object> staged = new HashMap<>();
        private final Set<String> removed = new HashSet<>();
        private boolean clear;

        @Override
        public Editor putString(String key, String value) {
            staged.put(key, value);
            removed.remove(key);
            return this;
        }

        @Override
        public Editor putStringSet(String key, Set<String> values) {
            staged.put(key, values == null ? null : new HashSet<>(values));
            removed.remove(key);
            return this;
        }

        @Override
        public Editor putInt(String key, int value) {
            staged.put(key, value);
            removed.remove(key);
            return this;
        }

        @Override
        public Editor putLong(String key, long value) {
            staged.put(key, value);
            removed.remove(key);
            return this;
        }

        @Override
        public Editor putFloat(String key, float value) {
            staged.put(key, value);
            removed.remove(key);
            return this;
        }

        @Override
        public Editor putBoolean(String key, boolean value) {
            staged.put(key, value);
            removed.remove(key);
            return this;
        }

        @Override
        public Editor remove(String key) {
            staged.remove(key);
            removed.add(key);
            return this;
        }

        @Override
        public Editor clear() {
            clear = true;
            return this;
        }

        @Override
        public boolean commit() {
            synchronized (FakeSharedPreferences.this) {
                if (clear) {
                    data.clear();
                }
                for (String key : removed) {
                    data.remove(key);
                }
                for (Map.Entry<String, Object> entry : staged.entrySet()) {
                    if (entry.getValue() == null) {
                        data.remove(entry.getKey());
                    } else {
                        data.put(entry.getKey(), entry.getValue());
                    }
                }
            }
            return true;
        }

        @Override
        public void apply() {
            commit();
        }
    }
}
