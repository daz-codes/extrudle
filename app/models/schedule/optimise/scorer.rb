class Schedule::Optimise
  # Evaluate candidate sequences without writing any schedule blocks. The
  # optimiser can reuse scores for lines left untouched by a trial move.
  class Scorer
    # An order can have late jobs on both lines. Keep its ID until we combine them.
    LineScore = Data.define(:late_order_ids, :late_minutes, :changeovers, :finish_minutes)

    def initialize(states)
      @states = states
    end

    def line_score(line_id, sequence)
      ends, changeovers = simulate(line_id, sequence)
      late = ends.select { |task, finish| finish > task.deadline }
      LineScore.new(
        late_order_ids: late.keys.map(&:order_id),
        late_minutes: late.sum { |task, finish| (finish - task.deadline) / 60 },
        changeovers:,
        finish_minutes: ends.sum { |_task, finish| (finish - @states[line_id].anchor) / 60 }
      )
    end

    def line_scores(sequences)
      sequences.to_h { |line_id, sequence| [ line_id, line_score(line_id, sequence) ] }
    end

    def total_score(sequences) = combine(line_scores(sequences))

    def combine(results)
      Score.new(
        late_orders: results.values.flat_map(&:late_order_ids).uniq.size,
        late_minutes: results.values.sum(&:late_minutes),
        changeovers: results.values.sum(&:changeovers),
        finish_minutes: results.values.sum(&:finish_minutes)
      )
    end

    private
      # Times each block on a line as Schedule::Reflow would, with automatic
      # changeovers as Schedule::Editor builds them. Returns each task's end.
      def simulate(line_id, sequence)
        state = @states.fetch(line_id)
        cursor = state.anchor
        previous_spec = nil
        changeovers = 0
        ends = {}

        state.queue(sequence).each do |item|
          if item.is_a?(Task) || item.spec_id
            if previous_spec && previous_spec != item.spec_id && state.changeover_minutes.positive?
              cursor = place(state, cursor, state.changeover_minutes)
              changeovers += 1
            end
            previous_spec = item.spec_id
          end
          minutes = item.is_a?(Task) ? item.minutes.fetch(line_id) : item.minutes
          cursor = place(state, cursor, minutes)
          ends[item] = cursor if item.is_a?(Task)
        end
        [ ends, changeovers ]
      end

      # Starts the block at the first time it fits around locked blocks; returns its end.
      def place(state, cursor, minutes)
        length = minutes * 60
        state.locked.each do |from, to|
          cursor = to if from < cursor + length && to > cursor
        end
        cursor + length
      end
  end
end
