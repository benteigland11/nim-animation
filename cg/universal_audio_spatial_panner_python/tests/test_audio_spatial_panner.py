import pytest
from src.audio_spatial_panner import SpatialPosition, get_gains, get_distance_filter

def test_stereo_distance_attenuation():
    # At distance 0, gain should be normal
    p1 = SpatialPosition(x=0, distance=0.0)
    g1 = get_gains(p1, layout="stereo")
    assert g1["FL"] == 0.707
    
    # At distance 1.0, gain should be halved (1/(1+1) = 0.5)
    p2 = SpatialPosition(x=0, distance=1.0)
    g2 = get_gains(p2, layout="stereo")
    assert g2["FL"] == pytest.approx(0.707 * 0.5, abs=1e-3)

def test_51_distance_attenuation():
    p = SpatialPosition(x=-1.0, y=-1.0, distance=1.0) # Hard Front-Left
    g = get_gains(p, layout="5.1")
    # Gain should be attenuated by 0.5
    assert g["FL"] == 0.5
    assert g["SL"] == 0.0

def test_distance_filter():
    # distance 0 = no filter
    assert get_distance_filter(0.0) == 22050.0
    
    # distance 1.0 = muffled
    f1 = get_distance_filter(1.0)
    assert 3000.0 < f1 < 5000.0
    
    # distance 2.0 = very muffled
    f2 = get_distance_filter(2.0)
    assert f2 < f1
