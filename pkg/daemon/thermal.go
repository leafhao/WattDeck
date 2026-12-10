package daemon

import (
	"encoding/json"
	"errors"
	"fmt"
	"github.com/charlie0129/batt/pkg/compatibility"
	"net/http"
	"os"
	"path/filepath"
)

// Protected by loopMu, including settings updates that race a maintenance pass.
type thermalPolicy struct {
	Threshold int  `json:"threshold"`
	Holding   bool `json:"holding"`
	path      string
}

func (d *Daemon) loadThermal(dir string) error {
	d.thermal.path = filepath.Join(dir, "wattdeck-thermal.json")
	data, err := os.ReadFile(d.thermal.path)
	if errors.Is(err, os.ErrNotExist) {
		return nil
	}
	if err != nil {
		return err
	}
	var threshold int
	if err := json.Unmarshal(data, &threshold); err != nil {
		return err
	}
	if !validThreshold(threshold) {
		return fmt.Errorf("invalid temperature threshold %d", threshold)
	}
	d.thermal.Threshold = threshold
	return nil
}

func validThreshold(value int) bool { return value == 0 || (value >= 30 && value <= 45) }

func (d *Daemon) thermalSettings(w http.ResponseWriter, r *http.Request) {
	d.loopMu.Lock()
	defer d.loopMu.Unlock()
	if r.Method == http.MethodPut {
		var value int
		if err := decodeJSON(r, &value); err != nil || !validThreshold(value) {
			d.fail(w, 400, errors.New("temperature must be 30–45 °C, or 0 to disable"))
			return
		}
		mode := d.getCapabilities().ChargeControlMode
		if value != 0 {
			if mode != compatibility.ChargeControlLegacy && mode != compatibility.ChargeControlAdapter {
				d.fail(w, 400, errors.New("temperature control unavailable in this mode"))
				return
			}
			if _, ok := d.batteryTemperature(); !ok {
				d.fail(w, 400, errors.New("no battery temperature reading"))
				return
			}
		}
		data, _ := json.Marshal(value)
		tmp := d.thermal.path + ".new"
		if err := os.WriteFile(tmp, data, 0600); err != nil {
			d.fail(w, 500, err)
			return
		}
		if err := os.Rename(tmp, d.thermal.path); err != nil {
			d.fail(w, 500, err)
			return
		}
		d.thermal.Threshold = value
	}
	writeJSON(w, 200, d.thermal)
}

func (d *Daemon) batteryTemperature() (float64, bool) {
	v, err := d.smc.Read("TB0T")
	if err != nil {
		return 0, false
	}
	c, err := v.Float64()
	return c, err == nil && c > 0 && c < 80
}

func shouldHoldThermal(limit int, holding bool, c float64, valid bool, adapter bool, charge int) bool {
	if limit == 0 || !valid || (adapter && charge <= 30) {
		return false
	}
	if holding {
		return c > float64(limit-2)
	}
	return c >= float64(limit)
}

// Only direct charge or opt-in adapter control reaches this point. In adapter
// mode the switch also disconnects wall power, so always reserve 30% battery.
func (d *Daemon) thermalHold(plugged, charging, adapter bool, charge int) (handled, success bool) {
	if !plugged || d.thermal.Threshold == 0 {
		d.thermal.Holding = false
		return false, false
	}
	c, valid := d.batteryTemperature()
	hold := shouldHoldThermal(d.thermal.Threshold, d.thermal.Holding, c, valid, adapter, charge)
	if hold && charging {
		if err := d.getCharger().Disable(); err != nil {
			return true, false
		}
	}
	wasHolding := d.thermal.Holding
	d.thermal.Holding = hold
	if hold {
		d.maintainedChargingInProgress = false
		return true, true
	}
	if wasHolding && !charging && adapter && charge <= 30 && charge < d.conf.UpperLimit() {
		if err := d.getCharger().Enable(); err != nil {
			return true, false
		}
		return true, true
	}
	return false, false
}
