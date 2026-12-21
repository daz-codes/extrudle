require "test_helper"

# Reprinting a bag's label on the floor (Slice 16d).
class Floor::LabelsControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as users(:floor) }

  test "the floor home and goods in link to it" do
    get floor_root_path
    assert_select "a[href=?]", floor_labels_path, text: "Reprint a label"
    get floor_deliveries_path
    assert_select "a[href=?]", floor_labels_path, text: "Reprint a label"
  end

  test "find a bag by its code, then print one label or both" do
    lot = lots(:jade_opening)
    get floor_labels_path
    assert_response :success
    assert_select "input[name=code][autofocus]"
    assert_select "section", count: 0

    get floor_labels_path(code: "1")
    assert_select "##{ActionView::RecordIdentifier.dom_id(lot)}", /#{lot.code}.*JADE.*1,000 kg/m
    assert_select "a[href=?]", labels_lots_path(ids: [ lot.id ], copies: 1), text: "Print 1 label"
    assert_select "a[href=?]", labels_lots_path(ids: [ lot.id ], copies: 2), text: "Print 2 labels"
    assert_no_match(/£|USD/, response.body)

    get labels_lots_path(ids: [ lot.id ], copies: 1)
    assert_response :success
    assert_select "article.lot-label", 1
  end

  test "an unknown code says so and keeps what was typed" do
    get floor_labels_path(code: "L-2026-0999")
    assert_select "[role=alert]", /No bag has the code L-2026-0999/
    assert_select "input[name=code][value=?]", "L-2026-0999"
  end

  test "a used-up bag can still be reprinted, with a warning" do
    get floor_labels_path(code: lots(:jade_used_up).code)
    assert_select "p", text: "This bag is used up."
  end
end
