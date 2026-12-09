require "application_system_test_case"

class ImportsTest < ApplicationSystemTestCase
  test "check a customers CSV, then import it" do
    file = Rails.root.join("tmp/customers-import-test.csv")
    File.write(file, "Name,Address\nAcme Trays Ltd,\"Unit 1, Acme Park\nLeeds\nLS1 1AA\"\n")
    sign_in users(:office)
    visit import_path("customers")
    attach_file "CSV file", file
    click_on "Check the file"

    assert_text "Acme Trays Ltd"
    assert_nil Customer.find_by(name: "Acme Trays Ltd"), "checking changes nothing"
    accept_confirm { click_on "Import 1 row" }
    assert_text "Imported customers: 1 created."
    assert_equal "Unit 1, Acme Park\nLeeds\nLS1 1AA", Customer.find_by!(name: "Acme Trays Ltd").address
  ensure
    FileUtils.rm_f(file)
  end
end
