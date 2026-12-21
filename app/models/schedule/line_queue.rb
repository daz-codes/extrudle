# The unlocked blocks of a line during one edit. Keys describe the order
# before Reflow assigns final positions and times.
class Schedule::LineQueue
  def initialize(blocks)
    @blocks = blocks
  end

  def ordered
    @blocks.reject(&:locked?).sort_by { [ _1.queue_key || Float::INFINITY, _1.id || Float::INFINITY ] }
  end

  def manual = ordered.reject(&:automatic?)

  def key_before(target)
    return target.queue_key - BigDecimal("0.5") if target

    (ordered.filter_map(&:queue_key).max || 0) + 1
  end

  # Position is one-based in the timeline, which also includes locked blocks.
  def key_at(position)
    return key_before(nil) unless position

    timeline = @blocks.sort_by { [ _1.starts_at || Time.zone.at(0), _1.position || 0 ] }
    key_before(timeline.drop(position - 1).detect { !_1.locked? })
  end

  # A drop on an automatic changeover goes before the following manual block.
  def target(before)
    raise Schedule::Error, "Locked blocks keep their time, so nothing can go before one in the queue" if before.locked?

    queue = ordered
    queue.drop(queue.index(before)).detect { !_1.automatic? }
  end

  def target_at(time, excluding:)
    manual.detect { _1 != excluding && _1.starts_at + (_1.duration_minutes * 30).seconds > time }
  end

  # The editor checks each crossed block before we change the key.
  def place(block, before:)
    return if before == block

    queue = manual
    others = queue - [ block ]
    from = queue.index(block)
    to = before ? others.index(before) : others.size
    first, last = [ from, to ].minmax
    others[first...last].each { yield _1 }
    block.queue_key = key_before(before)
  end
end
