.pragma library

// Places events that overlap in time side by side. Returns one entry per
// event: { event, lane, lanes }, where lanes is the number of columns the
// cluster of overlapping events needs.
function arrange(events) {
    var sorted = events.slice().sort(function(a, b) { return a.startMs - b.startMs || b.endMs - a.endMs })
    var result = []
    var cluster = []
    var clusterEnd = -Infinity
    function flush() {
        var lanes = 0
        for (var i = 0; i < cluster.length; ++i) lanes = Math.max(lanes, cluster[i].lane + 1)
        for (var j = 0; j < cluster.length; ++j) cluster[j].lanes = lanes
        result = result.concat(cluster)
        cluster = []
    }
    var laneEnds = []
    for (var k = 0; k < sorted.length; ++k) {
        var event = sorted[k]
        if (event.startMs >= clusterEnd) {
            flush()
            laneEnds = []
            clusterEnd = -Infinity
        }
        var lane = 0
        while (lane < laneEnds.length && laneEnds[lane] > event.startMs) lane++
        laneEnds[lane] = Math.max(event.endMs, event.startMs + 1800000)
        clusterEnd = Math.max(clusterEnd, laneEnds[lane])
        cluster.push({ event: event, lane: lane, lanes: 1 })
    }
    flush()
    return result
}
