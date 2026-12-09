namespace :demo do
  desc "Fill the next month's plan with made-up specs, orders and jobs for the customers already in the database (DAYS=30)"
  task busy_month: :environment do
    if Rails.env.production? && ENV["DEMO_SEEDS"] != "true"
      abort "demo:busy_month adds made-up orders, so it only runs on a demo (DEMO_SEEDS=true), never a real production database."
    end

    require Rails.root.join("db/demo/busy_month")
    puts Demo::BusyMonth.new(days: Integer(ENV.fetch("DAYS", "30"))).call.log
  end

  desc "Add made-up jobs done earlier this week, with finished logs and reels, and one running per line"
  task done_this_week: :environment do
    if Rails.env.production? && ENV["DEMO_SEEDS"] != "true"
      abort "demo:done_this_week adds made-up logs, so it only runs on a demo (DEMO_SEEDS=true)."
    end

    require Rails.root.join("db/demo/busy_month")
    puts Demo::DoneThisWeek.new.call.log
  end
end
