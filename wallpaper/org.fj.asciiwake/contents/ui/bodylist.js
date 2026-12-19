// Dense id list beside the existing per-cell objects.
// Lookup stays O(1) on the map. Iteration walks ids, not for-in.
// Removal swaps with the last slot so a reverse scan can drop cells safely.

function createList() {
    var map = {}
    var ids = []
    var live = 0
    return {
        map: map,
        ids: ids,
        get live() { return live },
        has: function(i) { return map[i] != null },
        get: function(i) { return map[i] },
        put: function(i, cell) {
            if (map[i] == null) {
                ids.push(i)
                live++
            }
            map[i] = cell
            return cell
        },
        removeSlot: function(slot) {
            var i = ids[slot]
            delete map[i]
            var last = ids.length - 1
            if (slot !== last)
                ids[slot] = ids[last]
            ids.pop()
            live--
            return i
        },
        clear: function() {
            for (var n = 0; n < ids.length; ++n)
                delete map[ids[n]]
            ids.length = 0
            live = 0
        }
    }
}
