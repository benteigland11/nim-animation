import pytest

from src.audio_energy_contour import block_rms_means, middle_peaks, three_part_energy


def test_block_rms_and_three_part_contour():
    means = block_rms_means([3, 4] * 6, 2)
    assert means == [pytest.approx(3.5355339059)] * 6
    assert three_part_energy([1, 1, 4, 4, 2, 2]) == (1.0, 4.0, 2.0)
    assert middle_peaks((1.0, 4.0, 2.0), minimum_margin=1.5)


def test_rejects_invalid_block_and_energy_shapes():
    with pytest.raises(ValueError):
        block_rms_means([1.0], 0)
    with pytest.raises(ValueError):
        three_part_energy([1.0, 2.0])
    with pytest.raises(ValueError):
        middle_peaks((1.0, 3.0), minimum_margin=0.0)


def test_trailing_partial_block_is_ignored():
    assert block_rms_means([3.0, 4.0, 100.0], 2) == [pytest.approx((12.5) ** 0.5)]
