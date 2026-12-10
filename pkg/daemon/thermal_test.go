package daemon

import (
	"github.com/charlie0129/gosmc"
	"net/http"
	"os"
	"path/filepath"
	"testing"
)

func TestThermalHysteresisAndReserve(t *testing.T) {
	cases := []struct {
		c                          float64
		charge                     int
		held, valid, adapter, want bool
	}{
		{36, 75, false, true, true, true}, {34, 75, true, true, true, true},
		{33, 75, true, true, true, false}, {42, 30, true, true, true, false},
		{42, 25, false, true, false, true}, {0, 75, true, false, true, false},
	}
	for _, c := range cases {
		if got := shouldHoldThermal(35, c.held, c.c, c.valid, c.adapter, c.charge); got != c.want {
			t.Errorf("%+v: got %v", c, got)
		}
	}
}

func TestThermalSettingsDurable(t *testing.T) {
	f := newFixture(t, firmwareLegacy)
	file := filepath.Join(f.dir, "wattdeck-thermal.json")
	if err := os.WriteFile(file, []byte("38"), 0600); err != nil {
		t.Fatal(err)
	}
	if err := f.d.loadThermal(f.dir); err != nil {
		t.Fatal(err)
	}
	if f.d.thermal.Threshold != 38 {
		t.Fatal("lost threshold")
	}
	f.mustServe(http.MethodPut, "/thermal", "46", 400)
	f.mustServe(http.MethodPut, "/thermal", "0", 200)
	if err := f.d.loadThermal(f.dir); err != nil || f.d.thermal.Threshold != 0 {
		t.Fatalf("disable did not persist: %v", err)
	}
}

type thermalSMC struct {
	SMC
	temperature float64
}

func (s *thermalSMC) Read(key string) (gosmc.Value, error) {
	if key != "TB0T" {
		return s.SMC.Read(key)
	}
	data, err := gosmc.EncodeFloat(gosmc.TypeFloat32, 4, s.temperature)
	return gosmc.Value{Key: key, DataType: gosmc.TypeFloat32, Bytes: data}, err
}

func TestHeatPausesAndRestoresCharge(t *testing.T) {
	f := newFixture(t, firmwareLegacy, withCharge(50), withCharging(true))
	sensor := &thermalSMC{SMC: f.d.smc, temperature: 36}
	f.d.smc = sensor
	if err := f.d.loadThermal(f.dir); err != nil {
		t.Fatal(err)
	}
	f.mustServe(http.MethodPut, "/thermal", "35", 200)
	f.d.maintainLoopForced()
	if f.smc.chargingEnabled(t) || !f.d.thermal.Holding {
		t.Fatal("over temperature: charge was not paused")
	}
	sensor.temperature = 34
	f.d.maintainLoopForced()
	if f.smc.chargingEnabled(t) {
		t.Fatal("restarted before cooling band")
	}
	sensor.temperature = 32
	f.d.maintainLoopForced()
	if !f.smc.chargingEnabled(t) || f.d.thermal.Holding {
		t.Fatal("did not resume normal policy")
	}
}
