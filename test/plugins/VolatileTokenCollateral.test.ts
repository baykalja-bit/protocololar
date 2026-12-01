import { loadFixture } from '@nomicfoundation/hardhat-network-helpers'
import { expect } from 'chai'
import { ethers } from 'hardhat'
import { bn, fp } from '../../common/numbers'
import { CollateralStatus } from '../../common/constants'
import { defaultFixture, ORACLE_ERROR, ORACLE_TIMEOUT, PRICE_TIMEOUT } from '../fixtures'
import { advanceTime } from '../utils/time'
import { expectPrice, setOraclePrice, setInvalidOracleTimestamp } from '../utils/oracles'

describe('VolatileTokenCollateral #fast', () => {
  async function deployFixture() {
    const { config } = await defaultFixture()
    const token = await (await ethers.getContractFactory('WETH9')).deploy()
    const feed = await (await ethers.getContractFactory('MockV3Aggregator')).deploy(8, bn('2000e8'))
    const collateral = await (
      await ethers.getContractFactory('VolatileTokenCollateral')
    ).deploy({
      priceTimeout: PRICE_TIMEOUT,
      chainlinkFeed: feed.address,
      oracleError: ORACLE_ERROR,
      erc20: token.address,
      maxTradeVolume: config.rTokenMaxTradeVolume,
      oracleTimeout: ORACLE_TIMEOUT,
      targetName_: ethers.utils.formatBytes32String('WETH'),
      delayUntilDefault: bn('86400'),
    })
    return { token, feed, collateral }
  }

  it('prices a volatile ERC20 directly and does not treat market drawdown as a peg failure', async () => {
    const { collateral } = await loadFixture(deployFixture)
    await collateral.refresh()
    expect(await collateral.isCollateral()).to.equal(true)
    expect(await collateral.targetName()).to.equal(ethers.utils.formatBytes32String('WETH'))
    expect(await collateral.refPerTok()).to.equal(fp('1'))
    expect(await collateral.targetPerRef()).to.equal(fp('1'))
    expect(await collateral.status()).to.equal(CollateralStatus.SOUND)
    await expectPrice(collateral.address, fp('2000'), ORACLE_ERROR, true)

    await setOraclePrice(collateral.address, bn('1000e8'))
    await collateral.refresh()
    await expectPrice(collateral.address, fp('1000'), ORACLE_ERROR, true)
    expect(await collateral.status()).to.equal(CollateralStatus.SOUND)
  })

  it('moves to IFFY on a stale oracle and DISABLED after the configured delay', async () => {
    const { collateral } = await loadFixture(deployFixture)
    await collateral.refresh()
    await setInvalidOracleTimestamp(collateral.address)
    await collateral.refresh()
    expect(await collateral.status()).to.equal(CollateralStatus.IFFY)

    // A recovered, fresh oracle restores SOUND before the default delay expires.
    await setOraclePrice(collateral.address, bn('1900e8'))
    await collateral.refresh()
    expect(await collateral.status()).to.equal(CollateralStatus.SOUND)

    await setInvalidOracleTimestamp(collateral.address)
    await collateral.refresh()
    expect(await collateral.status()).to.equal(CollateralStatus.IFFY)

    await advanceTime(86401)
    await collateral.refresh()
    expect(await collateral.status()).to.equal(CollateralStatus.DISABLED)
  })
})
