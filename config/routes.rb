Rails.application.routes.draw do
  resource :session
  resources :passwords, only: %i[ new create ]
  get "passwords/reset", to: "passwords#reset", as: :reset_password
  post "passwords/edit", to: "passwords#edit", as: :edit_password
  put "passwords", to: "passwords#update", as: :password

  namespace :admin do
    resources :users, only: %i[ index new create edit update destroy ]
    resources :staff_members, path: "staff", only: %i[ index new create edit update ]
    resource :backups, only: %i[ show create ]
    resources :devices, path: "computers", only: %i[ index create edit update ] do
      patch :revoke, on: :member
    end
  end

  resource :master_data, only: :show, controller: "master_data"
  resources :imports, path: "master_data/import", param: :kind, only: %i[ index show ] do
    member do
      get :template
      post :preview
      post :run
    end
  end
  resources :customers, except: :destroy do
    resources :delivery_sites, path: "sites", only: %i[ create edit update ]
  end
  resources :suppliers, only: %i[ index new create edit update ]
  resources :material_categories, only: %i[ index new create edit update ]
  resources :materials, only: %i[ index new create edit update ]
  resources :lines, only: %i[ index new create edit update ]
  resources :product_specs, except: :destroy do
    resources :line_rates, only: %i[ create update destroy ]
    get :summary, on: :member
    get :sku, on: :collection
  end

  resources :sales_orders, path: "orders", except: :destroy do
    member do
      patch :cancel
      patch :reopen
      patch :mark_dispatched
    end
    resources :lines, controller: "sales_order_lines", only: %i[ create edit update destroy ]
  end

  resources :goods_receipts, only: [] do
    resource :query, only: :destroy, controller: "goods_receipt_queries"
  end
  resources :purchase_orders, path: "purchasing", except: :destroy do
    member do
      patch :mark_sent
      post :email
      patch :resolve_email
      patch :back_to_draft
      patch :cancel
      patch :reopen
      patch :close_short
    end
    resources :lines, controller: "purchase_order_lines", only: %i[ create edit update destroy ]
    resources :receipts, controller: "goods_receipts", only: %i[ new create ]
  end

  get "stock" => "stock#show", as: :stock
  get "stock/variance" => "stock_variances#show", as: :stock_variance
  resources :lots, path: "stock/lots", only: %i[ index show new create ] do
    get :labels, on: :collection
    patch :move, on: :member
    resource :adjustment, controller: "lot_adjustments", only: %i[ new create ]
    resource :empty, controller: "lot_empties", only: %i[ create destroy ]
  end

  get "planner" => "planner#show", as: :planner
  get "planner/print" => "planner#print", as: :planner_print
  resource :plan_draft, path: "planner/draft", only: %i[ show create destroy ] do
    post :publish
  end
  resource :plan_optimisation, path: "planner/optimise", only: :create
  resources :schedule_blocks, path: "planner/blocks", only: %i[ create edit update destroy ] do
    member do
      patch :move
      patch :drop
      patch :place
    end
    resource :recipe, controller: "job_recipes", only: %i[ update destroy ]
  end

  # Production reports (Slice 15): output by year and month, and the daily meter readings.
  resources :production_reports, path: "reports/production", param: :month, only: %i[ index show ]
  resource :meter_readings, path: "meter-readings", only: %i[ show update ]

  resources :production_runs, path: "production", except: :destroy do
    get :blank, on: :collection
    resources :checks, controller: "run_checks", only: :create
    resources :material_loads, path: "materials", only: %i[ index create destroy ] do
      patch :empty, on: :member
    end
    resources :reels, only: %i[ index create edit update destroy ]
    resource :finish, controller: "run_finishes", only: %i[ show create ]
    resource :recipe, controller: "run_recipes", only: :update
    resource :pause, controller: "run_pauses", only: %i[ new create ]
  end

  get "dispatch" => "dispatch#show", as: :dispatch
  resources :delivery_notes, path: "dispatch/notes" do
    member do
      patch :mark_dispatched
      patch :undo_dispatch
    end
  end
  resources :sage_exports, path: "dispatch/sage", only: %i[ index create show ]

  get "floor" => "floor#show", as: :floor_root
  namespace :floor do
    resources :deliveries, only: %i[ index show ]
    # Reprint a bag's label by typing or scanning its code (Slice 16d).
    resource :labels, only: :show
    # The next few days of each line's plan; the floor can swap jobs (Daz, 4 Dec 2026).
    resource :plan, only: :show do
      patch "blocks/:id/move", action: :move, as: :move
    end
  end
  get "help" => "help#show", as: :help

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  get "up" => "rails/health#show", as: :rails_health_check

  root "home#show"
end
