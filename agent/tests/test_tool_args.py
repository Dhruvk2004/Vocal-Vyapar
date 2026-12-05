import pytest

from vv_agent.tool_args import normalize_product_names


def test_normalizes_product_names_without_changing_script_or_order():
    assert normalize_product_names([" Parle-G ", "பார்லே ஜி", "నీళ్ల బాటిల్"]) == [
        "Parle-G",
        "பார்லே ஜி",
        "నీళ్ల బాటిల్",
    ]


@pytest.mark.parametrize(
    "names",
    [
        None,
        [],
        [" "],
        ["x" * 81],
        ["water"] * 11,
        ["water", 3],
    ],
)
def test_rejects_product_name_batches_outside_the_contract(names):
    with pytest.raises(ValueError):
        normalize_product_names(names)
