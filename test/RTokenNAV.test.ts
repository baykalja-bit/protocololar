import { loadFixture } from '@nomicfoundation/hardhat-network-helpers'
import { expect } from 'chai'
import { ethers } from 'hardhat'
import { bn, fp } from '../common/numbers'
import { defaultFixture } from './fixtures'
import { setOraclePrice } from './utils/oracles'

describe('RTokenNAV #fast', () => {
  async function issuedRTokenFixture() {
    const fixture = await defaultFixture()
    const [owner] = await ethers.getSigners()
    const amount = fp('10000')

    // Fund and approve every asset in the initial basket, then issue RToken through Reserve.
    for (const collateral of fixture.basket) {
      const token = await ethers.getContractAt('ERC20Mock', await collateral.erc20())
      await token.mint(owner.address, amount)
      await token.approve(fixture.rToken.address, amount)
    }
    await fixture.rToken.issue(amount)

    const navLens = await (
      await ethers.getContractFactory('RTokenNAV')
    ).deploy(fixture.main.address)

    return { ...fixture, navLens, amount }
  }

  it('reports the value of current basket balances divided by issued RToken supply', async () => {
    const { navLens, basket } = await loadFixture(issuedRTokenFixture)

    const [navLow, navHigh, totalValueLow, totalValueHigh] = await navLens.nav()

    // All four fixture basket assets have a $1 oracle price with a 1% error band.
    expect(navLow).to.be.gt(fp('0.98'))
    expect(navLow).to.be.lt(fp('1'))
    expect(navHigh).to.be.gt(fp('1'))
    expect(navHigh).to.be.lt(fp('1.02'))
    expect(totalValueLow).to.be.gt(fp('9800'))
    expect(totalValueHigh).to.be.gt(fp('10000'))
    expect(basket.length).to.equal(4)
  })

  it('tracks changes in the underlying basket oracle prices', async () => {
    const { navLens, basket, assetRegistry } = await loadFixture(issuedRTokenFixture)

    for (const collateral of basket) {
      await setOraclePrice(collateral.address, bn('2e8'))
    }
    await assetRegistry.refresh()

    const [navLow, navHigh] = await navLens.nav()
    expect(navLow).to.be.gt(fp('1.96'))
    expect(navLow).to.be.lt(fp('2'))
    expect(navHigh).to.be.gt(fp('2'))
    expect(navHigh).to.be.lt(fp('2.04'))
  })
})
