import { Controller } from "@hotwired/stimulus"
import { beep } from "beep"

export default class extends Controller {
  static values = { allReady: Boolean }

  allReadyValueChanged(allReady, previous) {
    if (allReady && previous === false) beep(523, 659, 784)
  }
}
